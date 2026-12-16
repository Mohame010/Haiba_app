import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart' as just_audio;
import 'package:path_provider/path_provider.dart';
import 'package:shimmer/shimmer.dart';

import '../widgets/novel_icons.dart';
import '../../../core/services/app_window_mode_service.dart';
import '../../../core/services/audio_playback_coordinator.dart';
import '../../../../core/services/tts_cache_service.dart';
import '../../../../core/widgets/draggable_resizable_card.dart';
import '../../../core/helpers/app_logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/compact_expandable_text.dart';
import '../../../core/widgets/word_reason_context_card.dart';

import '../../data/mediapipe_novel_audio_service.dart';
import '../../data/ambient_crossfade_player.dart';
import '../../data/novel_ambience_service.dart';
import '../../data/novel_listening_quota.dart';
import '../../../../core/services/payment_settings_service.dart';
import '../../../core/services/screen_protection_service.dart';
import '../../../lectures/presentation/widgets/pdf_viewer_dialog.dart';
import '../../../study/presentation/screens/pdf_assistant_chat_screen.dart';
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
import '../widgets/novel_pdf_reader.dart';
import '../widgets/reader_color_dialog.dart';
import '../widgets/word_transcription_view.dart';
import '../widgets/word_meaning_order.dart';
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
  final Object _audioOwner = Object();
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
  List<String> _editionLevels = const [];
  NovelChapter? _chapter;
  NovelSpeechAudio? _speechAudio;
  bool _nativeNarrationActive = false;
  int _lastNowPlayingSecond = -1;
  bool _backgroundSubscriptionPromptPending = false;
  final List<NovelSpeechAudio> _speechSegments = [];
  final List<Duration> _speechSegmentOffsets = [];
  final List<int> _speechSegmentSourceOffsets = [];
  List<_SpeechChunk> _speechChunks = const [];
  int _speechSegmentIndex = 0;
  bool _speechSegmentTransitioning = false;
  Future<void>? _speechPrefetchFuture;
  bool _speechPrefetchSuspended = false;
  Future<void>? _chaptersPrefetchFuture;
  int _chaptersPrefetchEpoch = 0;
  bool _loading = true;
  bool _modelLoading = false;
  bool _voiceModelPreparing = false;
  bool _localTtsPreparing = false;
  double? _voiceModelProgress;
  bool _usageLoading = true;
  bool _hasSubscription = false;
  bool _subscriptionRequired = false;
  bool _quotaWriteInProgress = false;
  bool _wordLoading = false;
  bool _wordDialogOpen = false;
  bool _readingFocusMode = false;
  bool _playerCollapsed = false;
  bool _audioToggleInProgress = false;
  bool _notesFloatingVisible = false;
  bool _switchingChapter = false;
  bool _novelCompleted = false;
  String _readerVoiceId = _maleVoiceId;
  String? _readerTtsModelId = 'tiny_voca';
  String? _loadError;
  String _loadingMessage = 'جارٍ تحميل الرواية...';
  String? _backgroundPath;
  bool _showVideo = true;
  bool _showArabicTranslation = true;
  bool _videoFullscreenMode = false;
  int _subtitleTextMode = 0; // 0: EN+AR, 1: EN only, 2: Hidden
  double _subtitleFontScale = 1.0;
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
  int _windowModeCheckCountdown = 2;
  bool _windowModeCheckInProgress = false;
  DateTime? _windowSubscriptionCheckedAt;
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
  bool _showFirstMinuteCelebration = false;
  int _milestoneListeningSeconds = 0;
  int _lastRewardedListeningMilestoneSeconds = 0;
  bool _listeningMilestoneLoaded = false;
  bool _listeningMilestoneRewardInProgress = false;
  bool _listeningRewardFailureNotified = false;
  String? _listeningProgressScope;
  String _listeningCelebrationMessage =
      'عمرك بقي دقيقه علي هيبة اكيد عمرك الحقيقي ابتدي دلوقتي';
  Timer? _listeningTimer;
  Timer? _preferencesSaveTimer;
  Timer? _chapterCountdownTimer;
  int _chapterCountdown = 0;
  Offset _mixerOffset = const Offset(16, 96);
  final ValueNotifier<Offset> _mixerPosition = ValueNotifier(
    const Offset(16, 96),
  );

  void _updateState(VoidCallback update) => setState(update);

  void _onVoiceModelStateChanged() {
    if (!mounted) return;
    final preparing = MediaPipeNovelAudioService.voiceModelPreparing.value;
    final progress = MediaPipeNovelAudioService.voiceModelProgress.value;
    if (_voiceModelPreparing == preparing && _voiceModelProgress == progress) {
      return;
    }
    _updateState(() {
      _voiceModelPreparing = preparing;
      _voiceModelProgress = progress;
    });
  }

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
    AudioPlaybackCoordinator.register(
      _audioOwner,
      stop: _stopForAudioFocus,
      pause: _stopForAudioFocus,
      play: () async {
        if (!_player.playing) await _player.play();
      },
    );
    ScreenProtectionService.release();
    WidgetsBinding.instance.addObserver(this);
    _voiceModelPreparing = MediaPipeNovelAudioService.voiceModelPreparing.value;
    _voiceModelProgress = MediaPipeNovelAudioService.voiceModelProgress.value;
    MediaPipeNovelAudioService.voiceModelPreparing.addListener(
      _onVoiceModelStateChanged,
    );
    MediaPipeNovelAudioService.voiceModelProgress.addListener(
      _onVoiceModelStateChanged,
    );
    _loadNovel();
    _loadListeningUsage();
    _listeningProgressScope = _repository.currentUserId ?? 'guest';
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
      _player.playerStateStream.listen((state) {
        _onPlayerStateChanged(
          state.playing ? PlayerState.playing : PlayerState.paused,
        );
        unawaited(_updateNovelNowPlaying(state.playing));
      }),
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
      _preferencesSaveTimer?.cancel();
      unawaited(_saveReadingPreferences());
      unawaited(_verifyNovelWindowAccess());
      if (state == AppLifecycleState.paused) {
        unawaited(_handoffNarration());
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_nativeNarrationActive) unawaited(_resumeNarration());
      if (_backgroundSubscriptionPromptPending) {
        _backgroundSubscriptionPromptPending = false;
        unawaited(_showBackgroundSubscriptionPrompt());
      }
    }
  }

  Future<void> _handoffNarration({bool verifySubscription = true}) async {
    if (!Platform.isAndroid ||
        _nativeNarrationActive ||
        !_player.playing ||
        _speechSegments.length != 1)
      return;
    final handoffQuota = await _quota.loadStatus();
    if (!handoffQuota.allowed || handoffQuota.limitSeconds != null) {
      await _player.pause();
      return;
    }
    if (verifySubscription) {
      await PaymentSettingsService.instance.ensureLoaded();
      if (PaymentSettingsService.instance.isEnabled) {
        final status = await _quota.loadStatus();
        if (!status.hasSubscription) {
          await _player.pause();
          _backgroundSubscriptionPromptPending = true;
          return;
        }
      }
    } else if (!_hasSubscription && PaymentSettingsService.instance.isEnabled) {
      return;
    }
    if (!_player.playing) return;
    final audio = _speechSegments.first;
    if (audio.sourceAudioStart != Duration.zero || audio.sourceAudioEnd != null)
      return;
    _nativeNarrationActive = true;
    try {
      await _playbackChannel.invokeMethod<void>('handoff', {
        'playbackId': 'novel:${widget.novelId}:${_chapter?.id ?? ''}',
        'title': _chapter?.title ?? 'رواية',
        'url': audio.path,
        'positionMs': _player.position.inMilliseconds,
      });
      await _player.pause();
    } catch (_) {
      _nativeNarrationActive = false;
    }
  }

  Future<void> _resumeNarration() async {
    if (!_nativeNarrationActive) return;
    final isNativePlaybackActive =
        await _playbackChannel.invokeMethod<bool>('isActive') ?? false;
    if (!isNativePlaybackActive) {
      _nativeNarrationActive = false;
      final mediaId = await _playbackChannel.invokeMethod<String>('mediaId');
      final expectedId = 'novel:${widget.novelId}:${_chapter?.id ?? ''}';
      if (mediaId == expectedId) {
        final stoppedPosition =
            await _playbackChannel.invokeMethod<int>('position') ?? 0;
        final localPosition = Duration(milliseconds: stoppedPosition);
        final segmentOffset = _speechSegmentOffsets.isNotEmpty
            ? _speechSegmentOffsets[_speechSegmentIndex]
            : Duration.zero;
        _position = segmentOffset + localPosition;
        _positionNotifier.value = _position;
        await _saveReadingPreferences();
      }
      return;
    }
    final position = await _playbackChannel.invokeMethod<int>('position') ?? 0;
    final localPosition = Duration(milliseconds: position);
    final nativeIsPlaying =
        await _playbackChannel.invokeMethod<bool>('isPlaying') ?? false;
    await _player.seek(localPosition);
    final segmentOffset = _speechSegmentOffsets.isNotEmpty
        ? _speechSegmentOffsets[_speechSegmentIndex]
        : Duration.zero;
    _position = segmentOffset + localPosition;
    _positionNotifier.value = _position;
    await _saveReadingPreferences();
    await _playbackChannel.invokeMethod<void>('stop');
    _nativeNarrationActive = false;
    if (!nativeIsPlaying) return;
    if (mounted) {
      await AudioPlaybackCoordinator.claim(_audioOwner);
      unawaited(_player.play());
      _schedulePreferencesSave();
    }
  }

  Future<void> _stopForAudioFocus() async {
    if (_player.playing) await _player.pause();
    _nativeNarrationActive = false;
  }

  Future<void> _updateNovelNowPlaying(bool isPlaying) =>
      AudioPlaybackCoordinator.updateNowPlaying(
        owner: _audioOwner,
        title: _chapter?.title ?? _novel?.title ?? 'Q360 Education',
        artist: _novel?.title ?? 'Q360 Education',
        position: _position,
        duration: _duration,
        isPlaying: isPlaying,
      );

  Future<void> _showBackgroundSubscriptionPrompt() async {
    if (!mounted) return;
    final subscribe = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: const Text('لتتمكن من الاستماع في الخلفية اشترك.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('لاحقًا'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('اشتراك'),
          ),
        ],
      ),
    );
    if (subscribe == true && mounted) {
      final paid = await NovelSubscriptionSheet.show(context);
      if (paid == true) _hasSubscription = true;
    }
  }

  Future<bool> _confirmBackgroundExit() async {
    if (!_player.playing) return true;
    await PaymentSettingsService.instance.ensureLoaded();
    if (!PaymentSettingsService.instance.isEnabled) return true;
    final status = await _quota.loadStatus();
    _hasSubscription = status.hasSubscription;
    if (!_hasSubscription && mounted) await _showBackgroundSubscriptionPrompt();
    return true;
  }

  Future<bool> _verifyNovelWindowAccess({bool checkWhenPaused = false}) async {
    if (_windowModeCheckInProgress || (!_player.playing && !checkWhenPaused)) {
      return true;
    }
    _windowModeCheckInProgress = true;
    try {
      if (!await AppWindowModeService.isRestrictedWindow()) return true;

      final statusIsFresh =
          _hasSubscription &&
          _windowSubscriptionCheckedAt != null &&
          DateTime.now().difference(_windowSubscriptionCheckedAt!) <
              const Duration(seconds: 30);
      if (!statusIsFresh) {
        final status = await _quota.loadStatus();
        _windowSubscriptionCheckedAt = DateTime.now();
        if (mounted) {
          _updateState(() {
            _hasSubscription = status.hasSubscription;
            _listeningSeconds = status.secondsUsed;
          });
        }
      }
      if (_hasSubscription) return true;

      final wasPlaying = _player.playing;
      if (wasPlaying) await _player.pause();
      if (mounted && (wasPlaying || checkWhenPaused)) {
        unawaited(
          _showPaywall('اشترك للاستماع إلى الروايات في النافذة المنبثقة.'),
        );
      }
      return false;
    } on PlatformException catch (error, stackTrace) {
      AppLogger.log(
        'تعذر التحقق من وضع نافذة الرواية',
        name: 'NOVEL_PLAYBACK',
        error: error,
        stackTrace: stackTrace,
      );
      await _player.pause();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر التحقق من وضع النافذة، وتم إيقاف التشغيل.'),
          ),
        );
      }
      return false;
    } finally {
      _windowModeCheckInProgress = false;
    }
  }

  String? get _preparationMessage {
    if (_speechSegmentTransitioning) return 'جارٍ تجهيز نطق الفقرة التالية...';
    if (_voiceModelPreparing) {
      final progress = _voiceModelProgress;
      return progress == null
          ? 'جارٍ تجهيز صوت القارئ...'
          : 'جارٍ تجهيز صوت القارئ ${(progress * 100).round()}%';
    }
    if (_localTtsPreparing) return 'جارٍ القراءة...';
    if (_modelLoading) return 'جارٍ تجهيز الصوت...';
    return null;
  }

  @override
  void dispose() {
    AudioPlaybackCoordinator.unregister(_audioOwner);
    ScreenProtectionService.release();
    _chaptersPrefetchEpoch++;
    WidgetsBinding.instance.removeObserver(this);
    MediaPipeNovelAudioService.voiceModelPreparing.removeListener(
      _onVoiceModelStateChanged,
    );
    MediaPipeNovelAudioService.voiceModelProgress.removeListener(
      _onVoiceModelStateChanged,
    );
    _stopListeningTimer();
    _chapterCountdownTimer?.cancel();
    unawaited(_saveReadingPreferences());
    _preferencesSaveTimer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    if (!_nativeNarrationActive &&
        _player.playing &&
        _speechSegments.length == 1 &&
        (_hasSubscription || !PaymentSettingsService.instance.isEnabled)) {
      unawaited(_handoffNarration(verifySubscription: false));
    } else if (!_nativeNarrationActive) {
      unawaited(_setBackgroundPlayback(false));
    }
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

    return WillPopScope(
      onWillPop: _confirmBackgroundExit,
      child: NovelReaderPageLayout(
        novel: novel,
        chapter: chapter,
        pageColor: _pageColor,
        foregroundColor: _foregroundFor(_pageColor),
        backgroundPath: _backgroundPath,
        readingFocusMode: _readingFocusMode,
        videoBackdrop: _buildVideoBackdrop(chapter, novel),
        preparationMessage: _preparationMessage,
        reader: novel.readerPdfPath == null
            ? _buildReader(chapter)
            : NovelPdfReader(
                path: novel.readerPdfPath!,
                pageOffsets: novel.readerPdfPageOffsets,
                activeTextOffset: _activeWordStart,
                activeTextEnd: _activeWordEnd,
                highlightColor: _highlightColor,
                onTranslateSelection: (text, anchor, context) {
                  _showReadingChrome();
                  unawaited(
                    _openWord(
                      text,
                      anchorPosition: anchor,
                      contextOverride: context,
                    ),
                  );
                },
              ),
        player: _buildPlayer(chapter),
        ambientMixer: _buildAmbientMixerOverlay(),
        floatingNotes: _notesFloatingVisible ? _buildFloatingNotes() : null,
        chapterCountdown: _chapterCountdown,
        nextChapterTitle: nextChapter?.title,
        onNextChapter: nextChapter == null
            ? null
            : () => unawaited(_selectChapter(nextChapter)),
        onSettings: _showReadingSettings,
        editionLevels: _editionLevels,
        onSelectEdition: (level) => unawaited(_selectEdition(level)),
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
        showTranslation: _showArabicTranslation,
        onToggleTranslation: () => _updateState(
          () => _showArabicTranslation = !_showArabicTranslation,
        ),
        videoFullscreenMode: _videoFullscreenMode,
        onToggleVideoFullscreen:
            (chapter.videoSegments.isNotEmpty || novel.videoSegments.isNotEmpty)
            ? () => _updateState(() {
                _videoFullscreenMode = !_videoFullscreenMode;
                if (_videoFullscreenMode) _showVideo = true;
              })
            : null,
        fullscreenSubtitleOverlay: _videoFullscreenMode
            ? _buildFullscreenSubtitleOverlay(chapter)
            : null,
        onToggleVideo:
            (chapter.videoSegments.isNotEmpty || novel.videoSegments.isNotEmpty)
            ? () => _updateState(() {
                _showVideo = !_showVideo;
                if (!_showVideo) _videoFullscreenMode = false;
              })
            : null,
        onOpenStudyHub: _openStudyHub,
        onOpenChapterQuiz: novel.hideChapterTab
            ? null
            : () => unawaited(_openChapterQuiz(chapter)),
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
                message: _listeningCelebrationMessage,
                onCompleted: () {
                  if (!mounted) return;
                  _updateState(() => _showFirstMinuteCelebration = false);
                },
              )
            : null,
      ),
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
              isFullscreen: _videoFullscreenMode,
            );
          },
        );
      },
    );
  }

  (String, String) _activeSubtitlePair(NovelChapter chapter) {
    final aligned = alignNovelText(chapter.text, chapter.translation);
    if (aligned.isEmpty) return ('', '');
    final activeStart = _activeWordStart;
    if (activeStart == null) return aligned.first;
    var searchFrom = 0;
    for (final pair in aligned) {
      final idx = chapter.text.indexOf(pair.$1, searchFrom);
      final start = idx < 0 ? searchFrom : idx;
      final end = start + pair.$1.length;
      if (activeStart >= start && activeStart < end) {
        return pair;
      }
      searchFrom = end;
    }
    return aligned.first;
  }

  Widget _buildFullscreenSubtitleOverlay(NovelChapter chapter) {
    final pair = _activeSubtitlePair(chapter);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Subtitle text display controls
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.62),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _subtitleControlChip(
                  label: 'EN + AR',
                  selected: _subtitleTextMode == 0,
                  onTap: () => _updateState(() => _subtitleTextMode = 0),
                ),
                const SizedBox(width: 6),
                _subtitleControlChip(
                  label: 'EN فقط',
                  selected: _subtitleTextMode == 1,
                  onTap: () => _updateState(() => _subtitleTextMode = 1),
                ),
                const SizedBox(width: 6),
                _subtitleControlChip(
                  label: 'إخفاء النص',
                  selected: _subtitleTextMode == 2,
                  onTap: () => _updateState(() => _subtitleTextMode = 2),
                ),
                const SizedBox(width: 10),
                InkWell(
                  onTap: () => _updateState(
                    () => _subtitleFontScale = (_subtitleFontScale - 0.1).clamp(
                      0.8,
                      1.4,
                    ),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Icon(
                      Icons.text_decrease_rounded,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => _updateState(
                    () => _subtitleFontScale = (_subtitleFontScale + 0.1).clamp(
                      0.8,
                      1.4,
                    ),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Icon(
                      Icons.text_increase_rounded,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_subtitleTextMode != 2 && pair.$1.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      pair.$1,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 16 * _subtitleFontScale,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.4,
                      ),
                    ),
                  ),
                  if (_subtitleTextMode == 0 && pair.$2.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Directionality(
                      textDirection: TextDirection.rtl,
                      child: Text(
                        pair.$2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 14 * _subtitleFontScale,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFFDE68A),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _subtitleControlChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary
              : Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: 'IBM',
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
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
    selectedEditionLevel: value?.selectedEditionLevel,
    readerTtsModelId: value?.readerTtsModelId ?? _readerTtsModelId,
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
        onOpenPdf: _openStudyPdf,
      ),
    );
  }

  Future<void> _openStudyPdf(String url, String title) async {
    _speechPrefetchSuspended = true;
    _chaptersPrefetchEpoch++;
    _speech.cancelPendingSynthesis();
    try {
      await _player.pause();
      await _wordPlayer.stop();
      await _stopAllAmbience();
      if (mounted && _activeAmbienceSounds.isNotEmpty) {
        _updateState(() => _activeAmbienceSounds.clear());
      }
      unawaited(_syncBackgroundPlayback());
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => PdfViewerModal(pdfUrl: url, title: title),
        ),
      );
    } finally {
      _speechPrefetchSuspended = false;
    }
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
        if (result.totalCount > 0 && result.correctCount == result.totalCount) {
          unawaited(_awardChapterQuizPoints(result));
        }
        if (!mounted) return;
        setState(() {
          final updated = Map<String, NovelChapterQuizResult>.from(
            _quizResults,
          );
          final existing = updated[result.chapterId];
          if (existing == null ||
              result.correctCount >= existing.correctCount) {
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

  Future<void> _awardChapterQuizPoints(NovelChapterQuizResult result) async {
    try {
      final reward = await _repository.awardNovelProgressPoints(
        eventType: 'chapter_quiz',
        reference: result.chapterId,
        answers: result.answers,
      );
      if (mounted && reward.awarded) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'أحسنت! حصلت على ${reward.pointsAwarded} نقاط للفصل.',
            ),
          ),
        );
      }
    } catch (error, stackTrace) {
      AppLogger.log(
        'Unable to award novel chapter quiz points',
        name: 'NOVEL_PROGRESS',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تسجيل نقاط اختبار الفصل: $error')),
        );
      }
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

    final firstWordMatch = RegExp(
      r'\S+',
    ).firstMatch(chapterText.substring(matchStart, matchEnd));
    final wordStart = matchStart + (firstWordMatch?.start ?? 0);
    await _scrollToWord(wordStart, allowScrollUp: true);
  }
}
