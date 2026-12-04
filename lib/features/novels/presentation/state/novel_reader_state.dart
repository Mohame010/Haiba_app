import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart' as just_audio;
import 'package:path_provider/path_provider.dart';
import 'package:shimmer/shimmer.dart';

import '../widgets/novel_icons.dart';
import '../../../../core/services/tts_cache_service.dart';
import '../../../core/helpers/app_logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/compact_expandable_text.dart';

import '../../data/mediapipe_novel_audio_service.dart';
import '../../data/ambient_crossfade_player.dart';
import '../../data/novel_ambience_service.dart';
import '../../data/novel_listening_quota.dart';
import '../../../core/services/screen_protection_service.dart';
import '../../data/novel_reader_preferences.dart';
import '../../data/novels_repository.dart';
import '../../domain/novel_entities.dart';
import '../../domain/novel_audio_timestamps.dart';
import '../../domain/novel_word_normalizer.dart';
import '../../domain/novel_text_alignment.dart';
import '../widgets/novel_subscription_sheet.dart';
import '../widgets/novel_bookmarks_sheet.dart';
import '../widgets/novel_saved_words_screen.dart';
import '../widgets/novel_study_hub_sheet.dart';
import '../widgets/novel_chapter_quiz_screen.dart';
import '../widgets/novel_reader_status_widgets.dart';
import '../widgets/novel_reader_text_view.dart';
import '../widgets/reader_color_dialog.dart';
import '../widgets/word_transcription_view.dart';
import '../widgets/first_minute_celebration_overlay.dart';

import '../screens/novel_reader_screen.dart';

import '../widgets/novel_reader_page_layout.dart';
import '../widgets/novel_reader_player_panel.dart';
import '../widgets/novel_video_backdrop.dart';
part 'parts/reader_preferences.part.dart';
part 'parts/reader_scroll.part.dart';
part 'parts/reader_audio_state.part.dart';
part 'parts/reader_listening.part.dart';
part 'parts/reader_ambience.part.dart';
part 'parts/reader_playback.part.dart';
part 'parts/reader_word_audio.part.dart';
part 'parts/reader_annotations.part.dart';
part 'parts/reader_word_cards.part.dart';
part 'parts/reader_navigation.part.dart';
part 'parts/reader_content.part.dart';
part 'parts/reader_ambience_widgets.part.dart';
part 'parts/reader_player_widget.part.dart';
part 'parts/reader_player_settings.part.dart';
part 'parts/reader_settings.part.dart';

const _playbackChannel = MethodChannel('q360education/novel_playback');
const _femaleVoiceId = 'freya';
const _maleVoiceId = 'lucas';

class NovelReaderState extends State<NovelReaderScreen>
    with WidgetsBindingObserver {
  final _repository = NovelsRepository();
  final _player = just_audio.AudioPlayer();
  // Use the same just_audio backend for isolated words as for narration.
  // audioplayers' completion stream can miss the terminal event on some
  // Android audio sessions, leaving the word card's spinner stuck forever.
  final _wordPlayer = just_audio.AudioPlayer();
  final Map<NovelAmbientSound, AmbientCrossfadePlayer> _ambiencePlayers = {};
  final _speech = MediaPipeNovelAudioService();
  final _ambience = NovelAmbienceService();
  final _preferences = NovelReaderPreferencesStore();
  final _quota = NovelListeningQuota();
  final Set<String> _highlightedWords = {};
  final Map<String, String> _chapterNotes = {};
  final _readerScrollController = ScrollController();
  final ValueNotifier<Duration> _positionNotifier = ValueNotifier(
    Duration.zero,
  );
  final Map<int, GlobalKey> _wordKeys = {};
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Map<String, _PreparedChapterSpeech> _preparedChapters = {};

  Novel? _novel;
  NovelChapter? _chapter;
  NovelSpeechAudio? _speechAudio;
  final List<NovelSpeechAudio> _speechSegments = [];
  final List<Duration> _speechSegmentOffsets = [];
  final List<int> _speechSegmentSourceOffsets = [];
  List<_SpeechChunk> _speechChunks = const [];
  int _speechSegmentIndex = 0;
  bool _speechSegmentTransitioning = false;
  Future<void>? _speechPrefetchFuture;
  Future<void>? _chaptersPrefetchFuture;
  int _chaptersPrefetchEpoch = 0;
  bool _loading = true;
  bool _modelLoading = false;
  bool _usageLoading = true;
  bool _hasSubscription = false;
  bool _subscriptionRequired = false;
  bool _quotaWriteInProgress = false;
  bool _wordLoading = false;
  bool _readingFocusMode = false;
  bool _playerCollapsed = false;
  bool _notesFloatingVisible = false;
  bool _switchingChapter = false;
  bool _novelCompleted = false;
  String _readerVoiceId = _maleVoiceId;
  String? _loadError;
  String _loadingMessage = 'جارٍ تحميل الرواية...';
  String? _backgroundPath;
  bool _showVideo = true;
  double? _downloadProgress;
  double _englishFontSize = 19;
  double _arabicFontSize = 18;
  double _playbackRate = 1;
  double _wordPlaybackRate = 1;
  TranscriptionAccent _transcriptionAccent = TranscriptionAccent.both;
  Color _pageColor = AppColors.background;
  Color _textColor = AppColors.textPrimary;
  Color _highlightColor = const Color(0xffffe28a);
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  int _listeningSeconds = 0;
  int _pendingListeningSeconds = 0;
  int _savedWordsCount = 0;
  int _chapterBookmarkCount = 0;
  int _syncLineOffset = 0;
  int _subscriptionCheckCountdown = 30;
  int? _activeWordStart;
  int? _activeWordEnd;
  int? _evidenceStart;
  int? _evidenceEnd;
  Map<String, NovelChapterQuizResult> _quizResults = const {};
  final Map<String, NovelChapterQuizDraft> _quizDrafts = {};
  int? _pendingAutoScrollStart;
  bool _autoScrollRunning = false;
  final Set<NovelAmbientSound> _activeAmbienceSounds = {};
  final Set<NovelAmbientSound> _ambienceToggleInProgress = {};
  final Set<String> _bookmarkedChapterIds = {};
  final Set<NovelAmbientSound> _downloadingAmbienceSounds = {};
  final Map<NovelAmbientSound, double> _ambienceVolumes = {
    for (final sound in NovelAmbientSound.values) sound: 1,
  };
  bool _ambiencePanelVisible = false;
  bool _firstMinuteCelebrated = false;
  bool _showFirstMinuteCelebration = false;
  int _milestoneListeningSeconds = 0;
  Timer? _listeningTimer;
  Timer? _preferencesSaveTimer;
  Timer? _chapterCountdownTimer;
  int _chapterCountdown = 0;
  Offset _mixerOffset = const Offset(16, 96);
  final ValueNotifier<Offset> _mixerPosition = ValueNotifier(
    const Offset(16, 96),
  );

  void _updateState(VoidCallback update) => setState(update);

  void _applyBookmarkIndicators(
    NovelReaderPreferences? preferences,
    String? chapterId,
  ) {
    final bookmarks =
        preferences?.chapterBookmarks ?? const <String, List<int>>{};
    _bookmarkedChapterIds
      ..clear()
      ..addAll(
        bookmarks.entries
            .where((entry) => entry.value.isNotEmpty)
            .map((entry) => entry.key),
      );
    _chapterBookmarkCount = bookmarks[chapterId]?.length ?? 0;
  }

  @override
  void initState() {
    super.initState();
    ScreenProtectionService.release();
    WidgetsBinding.instance.addObserver(this);
    _loadNovel();
    _loadListeningUsage();
    unawaited(_loadListeningMilestone());
    _loadReadingPreferences();
    unawaited(_loadQuizResults());
    _subscriptions.add(_player.positionStream.listen(_updatePosition));
    _subscriptions.add(
      _player.durationStream.listen((duration) {
        if (duration == null) return;
        if (mounted && _speechSegments.length <= 1) {
          setState(() => _duration = duration);
        }
      }),
    );
    _subscriptions.add(
      _player.playerStateStream.listen(
        (state) => _onPlayerStateChanged(
          state.playing ? PlayerState.playing : PlayerState.paused,
        ),
      ),
    );
    _subscriptions.add(
      _player.processingStateStream
          .distinct()
          .where((state) => state == just_audio.ProcessingState.completed)
          .listen((_) => unawaited(_handleNarrationComplete())),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_flushListeningSeconds());
    }
  }

  @override
  void dispose() {
    ScreenProtectionService.release();
    _chaptersPrefetchEpoch++;
    WidgetsBinding.instance.removeObserver(this);
    _stopListeningTimer();
    _chapterCountdownTimer?.cancel();
    unawaited(_saveReadingPreferences());
    _preferencesSaveTimer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_setBackgroundPlayback(false));
    unawaited(_disposeAudioResources());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return NovelReaderLoadingView(message: _loadingMessage);
    if (_subscriptionRequired) {
      return NovelReaderSubscriptionView(
        onShowPaywall: () =>
            unawaited(_showPaywall('اشترك لفتح هذه الرواية والاستماع إليها.')),
      );
    }

    final novel = _novel;
    final chapter = _chapter;
    if (novel == null || chapter == null) {
      return NovelReaderUnavailableView(
        error: _loadError,
        onRetry: () {
          setState(() {
            _loading = true;
            _loadError = null;
          });
          unawaited(_loadNovel());
        },
      );
    }

    final chapterIndex = novel.chapters.indexWhere(
      (item) => item.id == chapter.id,
    );
    final nextChapter =
        chapterIndex >= 0 && chapterIndex + 1 < novel.chapters.length
        ? novel.chapters[chapterIndex + 1]
        : null;

    return NovelReaderPageLayout(
      novel: novel,
      chapter: chapter,
      pageColor: _pageColor,
      foregroundColor: _foregroundFor(_pageColor),
      backgroundPath: _backgroundPath,
      readingFocusMode: _readingFocusMode,
      videoBackdrop: _buildVideoBackdrop(chapter, novel),
      preparationMessage:
          !_player.playing && (_modelLoading || _speechSegmentTransitioning)
          ? (_speechSegmentTransitioning
                ? 'جارٍ تجهيز نطق الفقرة التالية...'
                : 'جارٍ تجهيز نطق الرواية...')
          : null,
      reader: _buildReader(chapter),
      player: _buildPlayer(chapter),
      ambientMixer: _buildAmbientMixerOverlay(),
      floatingNotes: _notesFloatingVisible ? _buildFloatingNotes() : null,
      chapterCountdown: _chapterCountdown,
      nextChapterTitle: nextChapter?.title,
      onNextChapter: nextChapter == null
          ? null
          : () => unawaited(_selectChapter(nextChapter)),
      onSettings: _showReadingSettings,
      onSelectChapter: (selected) => unawaited(_selectChapter(selected)),
      onCancelCountdown: _cancelNextChapterCountdown,
      onExitFocusMode: _showReadingChrome,
      onSavedWords: _showSavedWords,
      onBookmark: _addCurrentBookmark,
      onShowBookmarks: _showBookmarks,
      chapterBookmarkCount: _chapterBookmarkCount,
      bookmarkedChapterIds: _bookmarkedChapterIds,
      savedWordsCount: _savedWordsCount,
      showVideo: _showVideo,
      onToggleVideo:
          (chapter.videoSegments.isNotEmpty || novel.videoSegments.isNotEmpty)
          ? () => _updateState(() => _showVideo = !_showVideo)
          : null,
      onOpenStudyHub: _openStudyHub,
      onOpenChapterQuiz: () => unawaited(_openChapterQuiz(chapter)),
      chapterQuizResult: _quizResults[chapter.id],
      evidenceActive: _evidenceStart != null && _evidenceEnd != null,
      onClearEvidence: () => _updateState(() {
        _evidenceStart = null;
        _evidenceEnd = null;
      }),
      onReturnToQuiz: _quizDrafts.containsKey(chapter.id)
          ? () => unawaited(_openChapterQuiz(chapter))
          : null,
      floatingCelebration: _showFirstMinuteCelebration
          ? FirstMinuteCelebrationOverlay(
              onCompleted: () {
                if (!mounted) return;
                _updateState(() => _showFirstMinuteCelebration = false);
              },
            )
          : null,
    );
  }

  Widget? _buildVideoBackdrop(NovelChapter chapter, Novel novel) {
    if (!_showVideo) return null;

    final segments = chapter.videoSegments.isNotEmpty
        ? chapter.videoSegments
        : novel.videoSegments;

    if (segments.isEmpty) return null;

    return StreamBuilder<bool>(
      stream: _player.playingStream,
      initialData: _player.playing,
      builder: (context, playingSnap) {
        final isPlaying = playingSnap.data ?? false;
        return ValueListenableBuilder<Duration>(
          valueListenable: _positionNotifier,
          builder: (context, pos, _) {
            final sec = pos.inMilliseconds / 1000.0;
            return NovelVideoBackdrop(
              currentSeconds: sec,
              isPlaying: isPlaying,
              videoSegments: segments,
              pageColor: _pageColor,
              fallbackCoverUrl: novel.coverUrl,
            );
          },
        );
      },
    );
  }

  Future<void> _addCurrentBookmark() async {
    final chapter = _chapter;
    if (chapter == null) return;
    final preferences = await _preferences.load(widget.novelId);
    final bookmarks = Map<String, List<int>>.from(
      preferences?.chapterBookmarks ?? const <String, List<int>>{},
    );
    final positions = List<int>.from(bookmarks[chapter.id] ?? const <int>[]);
    final current = _position.inMilliseconds;
    if (!positions.any((value) => (value - current).abs() < 1500)) {
      positions.add(current);
      positions.sort();
    }
    bookmarks[chapter.id] = positions;
    await _preferences.save(
      widget.novelId,
      _copyPreferences(preferences, chapterBookmarks: bookmarks),
    );
    if (mounted) {
      _updateState(
        () => _applyBookmarkIndicators(
          _copyPreferences(preferences, chapterBookmarks: bookmarks),
          chapter.id,
        ),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ العلامة المرجعية لهذا الفصل')),
      );
    }
  }

  Future<void> _showBookmarks() async {
    final chapter = _chapter;
    if (chapter == null) return;
    final preferences = await _preferences.load(widget.novelId);
    if (!mounted) return;
    final positions = List<int>.from(
      preferences?.chapterBookmarks[chapter.id] ?? const <int>[],
    );
    final selected = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => NovelBookmarksSheet(
          chapterTitle: chapter.title,
          positions: positions,
          formatTime: _formatBookmarkTime,
          onDelete: (position) async {
            final updated = <String, List<int>>{
              for (final entry
                  in (preferences?.chapterBookmarks ??
                          const <String, List<int>>{})
                      .entries)
                entry.key: List<int>.from(entry.value),
            };
            updated[chapter.id] = List<int>.from(
              updated[chapter.id] ?? const <int>[],
            )..remove(position);
            if (updated[chapter.id]!.isEmpty) updated.remove(chapter.id);
            await _preferences.save(
              widget.novelId,
              _copyPreferences(preferences, chapterBookmarks: updated),
            );
            positions.remove(position);
            if (context.mounted) setSheetState(() {});
            if (mounted) {
              setState(
                () => _applyBookmarkIndicators(
                  _copyPreferences(preferences, chapterBookmarks: updated),
                  chapter.id,
                ),
              );
            }
          },
        ),
      ),
    );
    if (selected is! int || !mounted) return;
    _updateState(() {
      _position = Duration(milliseconds: selected);
      _positionNotifier.value = _position;
    });
    if (_speechSegments.isNotEmpty) await _playCurrentChapter();
    _schedulePreferencesSave();
  }

  NovelReaderPreferences _copyPreferences(
    NovelReaderPreferences? value, {
    Map<String, List<int>>? chapterBookmarks,
  }) => NovelReaderPreferences(
    fontSize: value?.fontSize ?? _englishFontSize,
    pageColor: value?.pageColor ?? _pageColor.toARGB32(),
    textColor: value?.textColor ?? _textColor.toARGB32(),
    backgroundPath: value?.backgroundPath ?? _backgroundPath,
    chapterPositions: value?.chapterPositions ?? const {},
    chapterSyncOffsets: value?.chapterSyncOffsets ?? const {},
    chapterBookmarks: chapterBookmarks ?? value?.chapterBookmarks ?? const {},
    mixerOffsetX: value?.mixerOffsetX,
    mixerOffsetY: value?.mixerOffsetY,
    highlightColor: value?.highlightColor ?? _highlightColor.toARGB32(),
    englishFontSize: value?.englishFontSize ?? _englishFontSize,
    arabicFontSize: value?.arabicFontSize ?? _arabicFontSize,
    playbackRate: value?.playbackRate ?? _playbackRate,
    wordPlaybackRate: value?.wordPlaybackRate ?? _wordPlaybackRate,
    readerVoiceId: value?.readerVoiceId ?? _readerVoiceId,
    lastChapterId: value?.lastChapterId ?? _chapter?.id,
  );

  String _formatBookmarkTime(int milliseconds) {
    final duration = Duration(milliseconds: milliseconds);
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  Future<void> _loadQuizResults() async {
    final results = await _repository.loadQuizResults(widget.novelId);
    if (!mounted) return;
    setState(() => _quizResults = results);
  }

  void _openStudyHub() {
    final novel = _novel;
    final chapter = _chapter;
    if (novel == null || chapter == null) return;
    unawaited(
      NovelStudyHubSheet.show(
        context,
        novel: novel,
        currentChapter: chapter,
        quizResults: _quizResults,
        onOpenChapterQuiz: (targetChapter) {
          unawaited(_openChapterQuiz(targetChapter));
        },
      ),
    );
  }

  Future<void> _openChapterQuiz(NovelChapter targetChapter) async {
    final novel = _novel;
    if (novel == null) return;
    final jumpRequest = await NovelChapterQuizScreen.open(
      context,
      novelTitle: novel.title,
      chapter: targetChapter,
      initialDraft: _quizDrafts[targetChapter.id],
      onRestart: () => _quizDrafts.remove(targetChapter.id),
      onCompleted: (result) {
        _quizDrafts.remove(targetChapter.id);
        unawaited(_repository.saveChapterQuizResult(novel.id, result));
        if (!mounted) return;
        setState(() {
          final updated = Map<String, NovelChapterQuizResult>.from(
            _quizResults,
          );
          final existing = updated[result.chapterId];
          if (existing == null || result.correctCount >= existing.correctCount) {
            updated[result.chapterId] = result;
          }
          _quizResults = updated;
        });
      },
    );
    if (jumpRequest != null && mounted) {
      await _jumpToEvidence(jumpRequest);
    }
  }

  Future<void> _jumpToEvidence(NovelEvidenceJumpRequest request) async {
    _quizDrafts[request.chapter.id] = request.draft;
    _cancelNextChapterCountdown();
    _pendingAutoScrollStart = null;
    if (_player.playing) {
      await _player.pause();
    }
    if (!mounted) return;
    if (_chapter?.id != request.chapter.id) {
      await _selectChapter(request.chapter, autoplay: false);
    }
    if (!mounted) return;

    final chapterText = request.chapter.text;
    final query = request.evidenceText.trim();
    if (query.isEmpty || chapterText.isEmpty) return;

    var matchStart = chapterText.indexOf(query);
    var matchEnd = matchStart >= 0 ? matchStart + query.length : -1;

    if (matchStart < 0) {
      final lowerText = chapterText.toLowerCase();
      final lowerQuery = query.toLowerCase();
      matchStart = lowerText.indexOf(lowerQuery);
      if (matchStart >= 0) {
        matchEnd = matchStart + query.length;
      }
    }

    if (matchStart < 0) {
      // Fallback: match the first 4+ significant words if punctuation/whitespace differs.
      final words = query
          .split(RegExp(r'\s+'))
          .where((w) => w.length >= 3)
          .take(4)
          .toList(growable: false);
      if (words.isNotEmpty) {
        final anchor = words.first.toLowerCase();
        final idx = chapterText.toLowerCase().indexOf(anchor);
        if (idx >= 0) {
          matchStart = idx;
          matchEnd = math.min(chapterText.length, idx + query.length);
        }
      }
    }

    if (matchStart < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تعذر تحديد موضع هذه الجملة بدقة داخل نص الفصل.',
            style: TextStyle(fontFamily: 'IBM'),
          ),
        ),
      );
      return;
    }

    setState(() {
      _readingFocusMode = false;
      _evidenceStart = matchStart;
      _evidenceEnd = matchEnd;
    });

    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_readerScrollController.hasClients) return;

    final firstWordMatch = RegExp(r'\S+').firstMatch(
      chapterText.substring(matchStart, matchEnd),
    );
    final wordStart = matchStart + (firstWordMatch?.start ?? 0);
    await _scrollToWord(wordStart, allowScrollUp: true);
  }
}
