import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:just_audio/just_audio.dart' as just_audio;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/tts_cache_service.dart';
import '../../../../core/widgets/draggable_resizable_card.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/word_reason_context_card.dart';
import '../../../lectures/presentation/widgets/video_player_widget.dart';
import '../../../lectures/presentation/widgets/video_player_widget.dart'
    show VideoPlayerWidgetController;
import '../../../lectures/data/datasources/notes_local_data_source.dart';
import '../../../lectures/data/models/lecture_content_model.dart';
import '../../../lectures/domain/entities/lecture_content_entity.dart';
import '../../../novels/data/novels_repository.dart';
import '../../../novels/data/novel_listening_quota.dart';
import '../../../novels/data/vocabulary_cache_service.dart';
import '../../../novels/domain/novel_entities.dart';
import '../../../novels/domain/novel_word_normalizer.dart';
import '../../../novels/presentation/widgets/word_transcription_view.dart';
import '../../../novels/presentation/widgets/word_meaning_order.dart';
import '../../../podcasts/data/services/podcast_translation_service.dart';
import '../../../podcasts/domain/entities/podcast_entity.dart';
import '../../../podcasts/presentation/widgets/podcast_settings_sheet.dart';
import '../../../podcasts/presentation/widgets/podcast_teleprompter_text.dart';
import '../../../podcasts/presentation/widgets/podcast_resources_sheet.dart';
import '../../data/repositories/educational_videos_repository.dart';
import '../../domain/entities/educational_video_entity.dart';

class EducationalVideoPlayerScreen extends StatefulWidget {
  const EducationalVideoPlayerScreen({super.key, required this.video});

  final EducationalVideoEntity video;

  @override
  State<EducationalVideoPlayerScreen> createState() =>
      _EducationalVideoPlayerScreenState();
}

class _EducationalVideoPlayerScreenState
    extends State<EducationalVideoPlayerScreen> {
  final VideoPlayerWidgetController _videoController =
      VideoPlayerWidgetController();
  final EducationalVideosRepository _repo = EducationalVideosRepository();
  final NovelsRepository _novelsRepo = NovelsRepository();
  final just_audio.AudioPlayer _wordPlayer = just_audio.AudioPlayer();
  final NovelListeningQuota _listeningQuota = NovelListeningQuota();
  Timer? _listeningQuotaTimer;
  bool _checkingListeningQuota = false;

  late EducationalVideoEntity _video;
  late PodcastEpisode _teleprompterEpisode;
  bool _hydratingSubtitles = true;
  final _notesSource = NotesLocalDataSourceImpl();
  List<VideoNoteEntity> _videoNotes = const [];
  Timer? _saveStateTimer;
  int _resumePositionSeconds = 0;
  bool _resumePositionApplied = false;

  bool _isVideoExpanded = false;
  PodcastReadingTheme _theme = PodcastReadingTheme.presets[0];
  double _englishFontSize = 18.0;
  double _arabicFontSize = 14.0;
  bool _showTranslation = true;
  TranscriptionAccent _transcriptionAccent = TranscriptionAccent.both;

  @override
  void initState() {
    super.initState();
    _video = widget.video;
    _teleprompterEpisode = _video.toPodcastEpisode();
    _videoController.isPlayingNotifier.addListener(_onVideoPlayingChanged);
    _listeningQuotaTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_checkVideoListeningQuota()),
    );
    unawaited(_restoreViewingState());
    unawaited(_loadVideoNotes());
    unawaited(_hydrate());
  }

  @override
  void dispose() {
    _listeningQuotaTimer?.cancel();
    _videoController.isPlayingNotifier.removeListener(_onVideoPlayingChanged);
    _saveStateTimer?.cancel();
    unawaited(_saveViewingState());
    unawaited(_wordPlayer.dispose());
    super.dispose();
  }

  void _onVideoPlayingChanged() {
    if (_videoController.isPlayingNotifier.value) {
      unawaited(_checkVideoListeningQuota(consume: false));
    }
  }

  Future<void> _checkVideoListeningQuota({bool consume = true}) async {
    if (_checkingListeningQuota || !_videoController.isPlayingNotifier.value)
      return;
    _checkingListeningQuota = true;
    try {
      final status = consume
          ? await _listeningQuota.consumeSeconds(5)
          : await _listeningQuota.loadStatus();
      if (!mounted) return;
      if (!status.allowed) {
        await _videoController.pause();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('انتهت حصة الاستماع والمشاهدة الحالية.'),
            ),
          );
        }
      }
    } finally {
      _checkingListeningQuota = false;
    }
  }

  String get _viewingStateKey => 'educational_video_${_video.id}';

  Future<void> _restoreViewingState() async {
    try {
      final box = await Hive.openBox<dynamic>('educational_video_viewing_v1');
      final saved = box.get(_viewingStateKey);
      if (saved is! Map || !mounted) return;
      final themeName = saved['theme']?.toString();
      final theme = PodcastReadingTheme.presets.firstWhere(
        (item) => item.name == themeName,
        orElse: () => PodcastReadingTheme.presets.first,
      );
      setState(() {
        _theme = theme;
        _englishFontSize = (saved['englishSize'] as num?)?.toDouble() ?? 18;
        _arabicFontSize = (saved['arabicSize'] as num?)?.toDouble() ?? 14;
        _showTranslation = saved['showTranslation'] as bool? ?? true;
      });
      final position = (saved['position'] as num?)?.toDouble() ?? 0;
      _resumePositionSeconds = position.round();
    } catch (_) {}
  }

  Future<void> _saveViewingState() async {
    try {
      final box = await Hive.openBox<dynamic>('educational_video_viewing_v1');
      await box.put(_viewingStateKey, {
        'position': _videoController.positionSecondsNotifier.value,
        'theme': _theme.name,
        'englishSize': _englishFontSize,
        'arabicSize': _arabicFontSize,
        'showTranslation': _showTranslation,
      });
    } catch (_) {}
  }

  void _scheduleViewingStateSave() {
    _saveStateTimer?.cancel();
    _saveStateTimer = Timer(const Duration(seconds: 2), _saveViewingState);
  }

  Future<void> _loadVideoNotes() async {
    try {
      final notes = await _notesSource.getVideoNotes(_viewingStateKey);
      if (mounted)
        setState(() => _videoNotes = notes.map((n) => n.toEntity()).toList());
    } catch (_) {}
  }

  Future<String?> _addVideoNote(int time, String text) async {
    final note = VideoNoteEntity(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      lectureId: _viewingStateKey,
      timestampSeconds: time,
      noteText: text,
      createdAt: DateTime.now(),
    );
    try {
      await _notesSource.saveVideoNote(VideoNoteModel.fromEntity(note));
      await _loadVideoNotes();
      return null;
    } catch (error) {
      return error.toString();
    }
  }

  Future<String?> _editVideoNote(VideoNoteEntity note, String text) async {
    try {
      await _notesSource.saveVideoNote(
        VideoNoteModel.fromEntity(
          VideoNoteEntity(
            id: note.id,
            lectureId: _viewingStateKey,
            timestampSeconds: note.timestampSeconds,
            noteText: text,
            createdAt: note.createdAt,
          ),
        ),
      );
      await _loadVideoNotes();
      return null;
    } catch (error) {
      return error.toString();
    }
  }

  Future<String?> _deleteVideoNote(VideoNoteEntity note) async {
    try {
      await _notesSource.deleteVideoNote(_viewingStateKey, note.id);
      await _loadVideoNotes();
      return null;
    } catch (error) {
      return error.toString();
    }
  }

  Future<void> _hydrate() async {
    var base = _video;
    try {
      base = await _repo.fetchVideoDetails(widget.video.id);
      if (mounted) setState(() => _video = base);
    } catch (_) {}
    final hydrated = await _repo.hydrateSubtitles(base);
    if (!mounted) return;
    setState(() {
      _video = hydrated;
      _teleprompterEpisode = hydrated.toPodcastEpisode();
      _hydratingSubtitles = false;
    });
  }

  void _cycleTheme() {
    final idx = PodcastReadingTheme.presets.indexWhere(
      (t) => t.name == _theme.name,
    );
    final next = PodcastReadingTheme
        .presets[(idx + 1) % PodcastReadingTheme.presets.length];
    setState(() => _theme = next);
  }

  void _onWordTap(
    String rawWord,
    NovelWord? dictWord,
    GlobalKey wordKey,
    String sentenceContext,
  ) {
    final cleanWord = normalizeNovelWord(rawWord);
    if (cleanWord.isEmpty) return;

    var wordObj =
        dictWord ??
        NovelWord(
          word: cleanWord,
          arabicMeaning: 'جاري البحث عن المعنى...',
          contextMeaning: '',
          transcription: '/$cleanWord/',
        );

    final lookupFuture = dictWord == null
        ? _novelsRepo.findWord(_teleprompterEpisode.id, cleanWord)
        : null;

    bool lookupApplied = false;
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.transparent,
      builder: (dialogContext) {
        final renderObject = wordKey.currentContext?.findRenderObject();
        final box = renderObject is RenderBox ? renderObject : null;
        final origin = box?.localToGlobal(Offset.zero) ?? const Offset(24, 160);
        final size = MediaQuery.sizeOf(dialogContext);
        final width = math.min(340.0, size.width - 24);
        final left = origin.dx.clamp(12.0, size.width - width - 12).toDouble();
        final top = (origin.dy - 200)
            .clamp(48.0, math.max(48.0, size.height - 420))
            .toDouble();

        bool isPronouncing = false;
        bool isSaved = false;

        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final otherMeanings = alternativeWordMeanings(wordObj);
            return Stack(
              children: [
                if (lookupFuture != null)
                  FutureBuilder<NovelWord?>(
                    future: lookupFuture,
                    builder: (context, snapshot) {
                      if (!lookupApplied &&
                          snapshot.hasData &&
                          snapshot.data != null) {
                        lookupApplied = true;
                        wordObj = snapshot.data!;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (ctx.mounted) setDialogState(() {});
                        });
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                DraggableResizableCard(
                  initialLeft: left,
                  initialTop: top,
                  initialWidth: width,
                  initialMaxHeight: math.min(size.height * 0.72, 540.0),
                  title: 'معنى الكلمة',
                  onClose: () => Navigator.pop(dialogContext),
                  child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                cleanWord,
                                textDirection: TextDirection.ltr,
                                textAlign: TextAlign.left,
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                  fontFamily: 'IBM',
                                  color: Color(0xFF17202A),
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: isPronouncing
                                  ? null
                                  : () async {
                                      setDialogState(
                                        () => isPronouncing = true,
                                      );
                                      try {
                                        await TtsCacheService.instance
                                            .pronounce(_wordPlayer, cleanWord);
                                      } finally {
                                        if (ctx.mounted) {
                                          setDialogState(
                                            () => isPronouncing = false,
                                          );
                                        }
                                      }
                                    },
                              icon: Icon(
                                isPronouncing
                                    ? Icons.graphic_eq_rounded
                                    : Icons.volume_up_rounded,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'المعاني بالترتيب',
                          style: TextStyle(
                            color: Color(0xff64748B),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            fontFamily: 'IBM',
                          ),
                        ),
                        Text(
                          primaryWordMeaning(wordObj),
                          softWrap: true,
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            color: Color(0xff17202A),
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'IBM',
                            height: 1.5,
                          ),
                        ),
                        if (otherMeanings.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          for (final entry in otherMeanings)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: Text(
                                '${entry.key.isEmpty ? '' : '${entry.key}: '}${entry.value.join('، ')}',
                                style: const TextStyle(
                                  color: Color(0xff52606D),
                                  fontSize: 13,
                                  fontFamily: 'IBM',
                                ),
                              ),
                            ),
                        ],
                        if (wordObj.transcription.isNotEmpty ||
                            wordObj.ukTranscription.isNotEmpty ||
                            wordObj.usTranscription.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          WordOrSentenceTranscriptionSection(
                            text: cleanWord,
                            ukPhonetic: wordObj.ukTranscription,
                            usPhonetic: wordObj.usTranscription,
                            fallbackPhonetic: wordObj.transcription,
                            initialAccent: _transcriptionAccent,
                            onAccentChanged: (accent) =>
                                _transcriptionAccent = accent,
                          ),
                        ],
                        const SizedBox(height: 10),
                        WordReasonContextCard(
                          queryText: cleanWord,
                          sentenceContext: sentenceContext,
                          preloadedMeaning:
                              wordObj.arabicMeaning == 'جاري البحث عن المعنى...'
                              ? null
                              : primaryWordMeaning(wordObj),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            FilledButton.icon(
                              onPressed: isSaved
                                  ? null
                                  : () async {
                                      final userId = Supabase
                                          .instance
                                          .client
                                          .auth
                                          .currentUser
                                          ?.id;
                                      if (userId == null) return;
                                      await VocabularyCacheService.instance
                                          .save(
                                            userId: userId,
                                            novelId: _video.id,
                                            word: wordObj,
                                            novelTitle: _video.title,
                                            chapterNumber: 1,
                                          );
                                      if (ctx.mounted) {
                                        setDialogState(() => isSaved = true);
                                      }
                                    },
                              style: FilledButton.styleFrom(
                                backgroundColor: isSaved
                                    ? const Color(0xFF10B981)
                                    : AppColors.primary,
                              ),
                              icon: Icon(
                                isSaved
                                    ? Icons.bookmark_added_rounded
                                    : Icons.bookmark_add_outlined,
                                size: 18,
                              ),
                              label: Text(
                                isSaved ? 'تم الحفظ' : 'حفظ في قاموسي',
                                style: const TextStyle(
                                  fontFamily: 'IBM',
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _onTranslatePhrase(String phrase, String _) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22.r)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: EdgeInsets.all(20.w),
          child: FutureBuilder<String>(
            future: PodcastTranslationService.instance.translateTextFree(
              phrase,
            ),
            builder: (context, snapshot) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'ترجمة الجملة',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 10.h),
                  Text(
                    phrase,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 13.5.sp,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  SizedBox(height: 12.h),
                  if (!snapshot.hasData)
                    const Center(child: CircularProgressIndicator())
                  else
                    Text(
                      snapshot.data ?? '',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final expandedHeight = math.min(
      MediaQuery.sizeOf(context).height * 0.48,
      380.h,
    );
    final compactHeight = 205.h;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _theme.pageColor,
        appBar: AppBar(
          backgroundColor: _theme.pageColor,
          elevation: 0,
          iconTheme: IconThemeData(color: _theme.textColor),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _video.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: _theme.textColor,
                ),
              ),
              if (_video.speakerName.isNotEmpty)
                Text(
                  _video.speakerName,
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 11.sp,
                    color: _theme.textColor.withAlpha(170),
                  ),
                ),
            ],
          ),
          actions: [
            IconButton(
              onPressed: () {
                setState(() => _showTranslation = !_showTranslation);
                _scheduleViewingStateSave();
              },
              icon: Icon(
                _showTranslation
                    ? Icons.translate_rounded
                    : Icons.subtitles_off_outlined,
                color: _showTranslation
                    ? _theme.highlightColor
                    : _theme.textColor.withAlpha(150),
              ),
              tooltip: 'إظهار/إخفاء الترجمة',
            ),
            IconButton(
              onPressed: () {
                _cycleTheme();
                _scheduleViewingStateSave();
              },
              icon: Icon(Icons.palette_outlined, color: _theme.textColor),
              tooltip: 'تغيير الثيم (${_theme.name})',
            ),
            IconButton(
              onPressed: () {
                setState(() {
                  _englishFontSize = _englishFontSize >= 24
                      ? 16.0
                      : _englishFontSize + 2;
                  _arabicFontSize = _arabicFontSize >= 20
                      ? 12.5
                      : _arabicFontSize + 1.5;
                });
                _scheduleViewingStateSave();
              },
              icon: Icon(Icons.format_size_rounded, color: _theme.textColor),
              tooltip: 'حجم الخط',
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              // Expandable inline Video Player (NO fullscreen)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 14.w),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  height: _isVideoExpanded ? expandedHeight : compactHeight,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(18.r),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(35),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: VideoPlayerWidget(
                    key: ValueKey(_video.videoUrl),
                    videoUrl: _video.videoUrl,
                    title: _video.title,
                    playerController: _videoController,
                    disableFullscreen: true,
                    isExpanded: _isVideoExpanded,
                    onExpandToggle: () =>
                        setState(() => _isVideoExpanded = !_isVideoExpanded),
                    initialPositionSeconds: _resumePositionSeconds,
                    onProgressChanged: (position, _) {
                      if (!_resumePositionApplied &&
                          _resumePositionSeconds > 0) {
                        _resumePositionApplied = true;
                        unawaited(
                          _videoController.seekTo(
                            Duration(seconds: _resumePositionSeconds),
                          ),
                        );
                      }
                      _scheduleViewingStateSave();
                    },
                    notes: _videoNotes,
                    onAddNote: _addVideoNote,
                    onEditNote: _editVideoNote,
                    onDeleteNote: _deleteVideoNote,
                  ),
                ),
              ),
              SizedBox(height: 10.h),
              if (_video.pdfAttachments.isNotEmpty || _video.exams.isNotEmpty)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => PodcastResourcesSheet.show(
                      context,
                      episode: PodcastEpisode(
                        id: 'edu_video_${_video.id}',
                        title: _video.title,
                        description: _video.description,
                        host: _video.speakerName,
                        audioUrl: _video.videoUrl,
                        durationSeconds: _video.durationSeconds,
                        text: _video.subtitleText,
                        translation: _video.translationText,
                        pdfAttachments: _video.pdfAttachments,
                        exams: _video.exams,
                      ),
                      localExams: const [],
                    ),
                    icon: const Icon(Icons.attach_file_rounded),
                    label: Text(
                      'المرفقات والامتحانات (${_video.pdfAttachments.length + _video.exams.length})',
                    ),
                  ),
                ),
              // Synced Podcast-style Teleprompter Subtitles
              Expanded(
                child: _hydratingSubtitles
                    ? const Center(child: CircularProgressIndicator())
                    : _teleprompterEpisode.text.trim().isEmpty
                    ? Center(
                        child: Text(
                          'لا تتوفر ترجمة نصية لهذا الفيديو حاليًا.',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 13.sp,
                            color: _theme.textColor.withAlpha(160),
                          ),
                        ),
                      )
                    : ValueListenableBuilder<double>(
                        valueListenable:
                            _videoController.positionSecondsNotifier,
                        builder: (context, seconds, _) {
                          return ValueListenableBuilder<bool>(
                            valueListenable: _videoController.isPlayingNotifier,
                            builder: (context, isPlaying, _) {
                              return PodcastTeleprompterText(
                                episode: _teleprompterEpisode,
                                currentSeconds: seconds,
                                totalDurationSeconds:
                                    _videoController.duration.inSeconds > 0
                                    ? _videoController.duration.inSeconds
                                    : _video.durationSeconds,
                                isPlaying: isPlaying,
                                englishFontSize: _englishFontSize,
                                arabicFontSize: _arabicFontSize,
                                textColor: _theme.textColor,
                                highlightColor: _theme.highlightColor,
                                pageColor: _theme.pageColor,
                                showTranslation: _showTranslation,
                                preferGeminiTranslation: true,
                                onWordTap: _onWordTap,
                                onTranslatePhrase: _onTranslatePhrase,
                                onLineTap: (targetSec) {
                                  unawaited(
                                    _videoController.seekTo(
                                      Duration(
                                        milliseconds: (targetSec * 1000)
                                            .round(),
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
