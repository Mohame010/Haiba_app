import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:just_audio/just_audio.dart';

import '../../../../core/widgets/draggable_resizable_card.dart';
import '../../../core/services/app_window_mode_service.dart';
import '../../../core/services/audio_playback_coordinator.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/helpers/app_logger.dart';
import '../../../core/services/payment_settings_service.dart';
import '../../../core/widgets/word_reason_context_card.dart';
import '../../../novels/data/novel_listening_quota.dart';
import '../../../novels/data/novel_reader_preferences.dart';
import '../../../novels/data/novels_repository.dart';
import '../../../novels/domain/novel_entities.dart';
import '../../../novels/presentation/widgets/first_minute_celebration_overlay.dart';
import '../../../novels/presentation/widgets/novel_saved_words_screen.dart';
import '../../../novels/presentation/widgets/novel_subscription_sheet.dart';
import '../../../novels/presentation/widgets/word_transcription_view.dart';
import '../../../novels/presentation/widgets/word_meaning_order.dart';
import '../../data/services/podcast_cache_service.dart';
import '../../data/services/podcast_translation_service.dart';
import '../../domain/entities/podcast_entity.dart';
import '../widgets/podcast_ambience_overlay.dart';
import '../widgets/podcast_ambience_sheet.dart';
import '../widgets/podcast_resources_sheet.dart';
import '../widgets/podcast_settings_sheet.dart';
import '../widgets/podcast_teleprompter_text.dart';
import '../widgets/audiobook_vinyl_stage.dart';
import '../widgets/podcast_video_backdrop.dart';
import '../widgets/podcast_wave_visualizer.dart';

class PodcastPlayerScreen extends StatefulWidget {
  const PodcastPlayerScreen({super.key, required this.episode});

  final PodcastEpisode episode;

  @override
  State<PodcastPlayerScreen> createState() => _PodcastPlayerScreenState();
}

class _PodcastPlayerScreenState extends State<PodcastPlayerScreen>
    with WidgetsBindingObserver {
  static const MethodChannel _playbackChannel = MethodChannel(
    'q360education/novel_playback',
  );

  final AudioPlayer _audioPlayer = AudioPlayer();
  final Object _audioOwner = Object();
  final AudioPlayer _wordPlayer = AudioPlayer();
  final NovelsRepository _novelsRepo = NovelsRepository();
  final PodcastAmbienceController _ambienceController =
      PodcastAmbienceController();
  final ValueNotifier<double> _currentSecondsNotifier = ValueNotifier<double>(
    0.0,
  );

  PodcastReadingTheme _theme =
      PodcastReadingTheme.presets[0]; // Default: Classic ('كلاسيكي')
  double _englishFontSize = 19.0;
  double _arabicFontSize = 14.5;
  bool _showTranslation = true;
  bool _showVideo = true;
  bool _isControlsExpanded = true;

  double _currentSeconds = 0.0;
  int _totalDurationSeconds = 0;
  bool _isPlaying = false;
  double _playbackSpeed = 1.0;
  bool _isLoading = true;
  String? _errorMessage;
  bool _hasSubscription = false;
  bool _nativePlaybackActive = false;
  Future<void>? _nativeHandoffFuture;
  int _lastNowPlayingSecond = -1;
  bool _backgroundPromptPending = false;
  bool _restoredPodcastState = false;
  Timer? _savePodcastStateTimer;
  bool _playbackAccessCheckInProgress = false;
  bool _popupSheetShown = false;
  DateTime? _subscriptionCheckedAt;
  TranscriptionAccent _transcriptionAccent = TranscriptionAccent.both;

  StreamSubscription? _posSub;
  StreamSubscription? _stateSub;
  StreamSubscription? _durationSub;
  Timer? _quotaTimer;
  Timer? _playbackAccessTimer;
  final NovelListeningQuota _quota = NovelListeningQuota();
  final NovelReaderPreferencesStore _preferences =
      NovelReaderPreferencesStore();
  Timer? _milestoneTimer;
  int _milestoneListeningSeconds = 0;
  int _lastRewardedListeningMilestoneSeconds = 0;
  bool _listeningMilestoneLoaded = false;
  bool _listeningMilestoneRewardInProgress = false;
  bool _listeningRewardFailureNotified = false;
  bool _showListeningCelebration = false;
  String _listeningCelebrationMessage = '';
  String? _listeningProgressScope;

  List<PodcastExamAttachment> _localExams = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AudioPlaybackCoordinator.register(
      _audioOwner,
      stop: _stopForAudioFocus,
      pause: _stopForAudioFocus,
      play: _playForRemoteControl,
    );
    _totalDurationSeconds = widget.episode.durationSeconds;
    unawaited(PodcastCacheService.instance.saveEpisode(widget.episode));
    _loadLocalResources();
    unawaited(_loadListeningMilestone());
    unawaited(_refreshSubscriptionStatus());
    _initAudio();
  }

  String get _podcastStateKey => 'podcast_${widget.episode.id}';

  Future<void> _restorePodcastState() async {
    try {
      final box = await Hive.openBox<dynamic>('podcast_viewing_state_v1');
      final saved = box.get(_podcastStateKey);
      if (saved is Map && mounted) {
        final theme = PodcastReadingTheme.presets.firstWhere(
          (item) => item.name == saved['theme'],
          orElse: () => PodcastReadingTheme.presets.first,
        );
        setState(() {
          _theme = theme;
          _englishFontSize = (saved['englishSize'] as num?)?.toDouble() ?? 19;
          _arabicFontSize = (saved['arabicSize'] as num?)?.toDouble() ?? 14.5;
          _showTranslation = saved['showTranslation'] as bool? ?? true;
          _showVideo = saved['showVideo'] as bool? ?? true;
        });
        _savedResumePosition = (saved['position'] as num?)?.toInt() ?? 0;
      }
      if (!kIsWeb && Platform.isAndroid) {
        final active =
            await _playbackChannel.invokeMethod<bool>('isActive') ?? false;
        final mediaId = await _playbackChannel.invokeMethod<String>('mediaId');
        if (mediaId == widget.episode.id) {
          final nativePosition =
              await _playbackChannel.invokeMethod<int>('position') ?? 0;
          _savedResumePosition = nativePosition ~/ 1000;
          _nativePlaybackActive = active;
        }
      }
      _restoredPodcastState = true;
    } catch (_) {
      _restoredPodcastState = true;
    }
  }

  int _savedResumePosition = 0;

  void _schedulePodcastStateSave() {
    if (_savePodcastStateTimer?.isActive ?? false) return;
    _savePodcastStateTimer = Timer(const Duration(seconds: 5), () {
      _savePodcastStateTimer = null;
      unawaited(_savePodcastState());
    });
  }

  Future<void> _savePodcastState() async {
    if (!_restoredPodcastState) return;
    var position = _audioPlayer.position.inSeconds;
    try {
      final box = await Hive.openBox<dynamic>('podcast_viewing_state_v1');
      if (!kIsWeb && Platform.isAndroid && _nativePlaybackActive) {
        final mediaId = await _playbackChannel.invokeMethod<String>('mediaId');
        if (mediaId == widget.episode.id) {
          final nativePosition = await _playbackChannel.invokeMethod<int>(
            'position',
          );
          if (nativePosition != null) position = nativePosition ~/ 1000;
        }
      }
      await box.put(_podcastStateKey, {
        'position': position,
        'theme': _theme.name,
        'englishSize': _englishFontSize,
        'arabicSize': _arabicFontSize,
        'showTranslation': _showTranslation,
        'showVideo': _showVideo,
      });
    } catch (_) {}
  }

  Future<void> _loadLocalResources() async {
    final exams = await PodcastCacheService.instance.getLocalExamAttachments(
      widget.episode.id,
    );
    if (mounted) {
      setState(() {
        _localExams = exams;
      });
    }
  }

  Future<void> _initAudio() async {
    try {
      await AudioPlaybackCoordinator.initialize();
      await _restorePodcastState();
      _currentSeconds = _savedResumePosition.toDouble();
      _currentSecondsNotifier.value = _currentSeconds;
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });

      _durationSub = _audioPlayer.durationStream.listen((duration) {
        if (duration != null && mounted) {
          setState(() {
            _totalDurationSeconds = duration.inSeconds;
          });
        }
      });

      _posSub = _audioPlayer
          .createPositionStream(
            steps: 1000,
            minPeriod: const Duration(milliseconds: 50),
            maxPeriod: const Duration(milliseconds: 100),
          )
          .listen((position) {
            final sec = position.inMilliseconds / 1000.0;
            _currentSeconds = sec;
            _currentSecondsNotifier.value = sec;
            if (sec.floor() != _lastNowPlayingSecond) {
              _lastNowPlayingSecond = sec.floor();
              unawaited(_updateNowPlaying(_isPlaying));
            }
            _schedulePodcastStateSave();
          });

      _stateSub = _audioPlayer.playerStateStream.listen((state) {
        if (mounted) {
          setState(() {
            _isPlaying =
                state.playing &&
                state.processingState != ProcessingState.completed;
          });
        }
        unawaited(
          _updateNowPlaying(
            state.playing && state.processingState != ProcessingState.completed,
          ),
        );
        if (state.playing &&
            state.processingState != ProcessingState.completed) {
          _startListeningMilestoneTimer();
          _startPlaybackAccessMonitor();
          if (WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.paused) {
            unawaited(_enableBackgroundPlayback());
          }
        } else {
          _stopListeningMilestoneTimer();
          _stopPlaybackAccessMonitor();
          _quotaTimer?.cancel();
          _quotaTimer = null;
          if (!_nativePlaybackActive) unawaited(_setBackgroundPlayback(false));
          unawaited(_saveListeningMilestoneProgress());
        }
      });

      final rawAudioUrl = widget.episode.audioUrl.trim();
      final audioUrl = rawAudioUrl.replaceAll(' ', '%20');

      // Check if audio file was already cached locally
      final cachedFile = await PodcastCacheService.instance.getCachedAudioFile(
        widget.episode.id,
      );
      if (cachedFile != null &&
          await cachedFile.exists() &&
          await cachedFile.length() > 1024) {
        await _audioPlayer.setFilePath(cachedFile.path);
      } else {
        await _audioPlayer.setUrl(audioUrl);
        // Cache audio file in background for subsequent offline & instant plays
        unawaited(
          PodcastCacheService.instance.cacheAudioFile(
            widget.episode.id,
            audioUrl,
          ),
        );
      }
      if (_savedResumePosition > 0) {
        await _audioPlayer.seek(Duration(seconds: _savedResumePosition));
      }
      if (_nativePlaybackActive && mounted) {
        await _resumeFromBackground();
      }

      if (mounted) {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'تعذر تحميل الصوت: $e';
        });
      }
    }
  }

  Future<void> _stopForAudioFocus() async {
    if (_audioPlayer.playing) await _audioPlayer.pause();
    _nativePlaybackActive = false;
  }

  Future<void> _playForRemoteControl() async {
    if (!_audioPlayer.playing) await _audioPlayer.play();
  }

  Future<void> _updateNowPlaying(bool isPlaying) =>
      AudioPlaybackCoordinator.updateNowPlaying(
        owner: _audioOwner,
        title: widget.episode.title,
        artist: widget.episode.host,
        position: Duration(milliseconds: (_currentSeconds * 1000).round()),
        duration: Duration(seconds: _totalDurationSeconds),
        isPlaying: isPlaying,
      );

  Future<void> _refreshSubscriptionStatus() async {
    try {
      final status = await _quota.loadStatus();
      _subscriptionCheckedAt = DateTime.now();
      if (!mounted) return;
      setState(() {
        _hasSubscription = status.hasSubscription;
      });
    } catch (error, stackTrace) {
      _subscriptionCheckedAt = DateTime.now();
      if (mounted) setState(() => _hasSubscription = false);
      AppLogger.log(
        'Unable to verify podcast subscription',
        name: 'PODCAST_PLAYBACK',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _savePodcastStateTimer?.cancel();
      unawaited(_savePodcastState());
    }
    if (state == AppLifecycleState.paused) {
      if (_audioPlayer.playing) {
        unawaited(_enableBackgroundPlayback());
      } else {
        unawaited(_setBackgroundPlayback(false));
      }
      return;
    }
    if (state == AppLifecycleState.resumed) {
      if (_backgroundPromptPending) {
        _backgroundPromptPending = false;
        unawaited(_showBackgroundPrompt());
      }
      if (_nativePlaybackActive) {
        unawaited(_resumeFromBackground());
      } else {
        unawaited(_setBackgroundPlayback(false));
      }
      if (_audioPlayer.playing) {
        unawaited(_checkPlaybackWindowMode());
        if (!PaymentSettingsService.instance.isEnabled || _hasSubscription) {
          unawaited(_handoffToNative());
        }
      }
    }
  }

  void _startPlaybackAccessMonitor() {
    if (_playbackAccessTimer != null) return;
    _playbackAccessTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_checkPlaybackWindowMode()),
    );
  }

  void _stopPlaybackAccessMonitor() {
    _playbackAccessTimer?.cancel();
    _playbackAccessTimer = null;
  }

  Future<bool> _checkPlaybackWindowMode() async {
    if (_playbackAccessCheckInProgress || !_audioPlayer.playing) return true;
    _playbackAccessCheckInProgress = true;
    try {
      return await _verifyWindowAccess();
    } finally {
      _playbackAccessCheckInProgress = false;
    }
  }

  Future<bool> _verifyWindowAccess() async {
    try {
      if (!await AppWindowModeService.isRestrictedWindow()) return true;
      await PaymentSettingsService.instance.ensureLoaded();
      if (!PaymentSettingsService.instance.isEnabled) return true;
      final statusIsFresh =
          _hasSubscription &&
          _subscriptionCheckedAt != null &&
          DateTime.now().difference(_subscriptionCheckedAt!) <
              const Duration(seconds: 30);
      if (!statusIsFresh) await _refreshSubscriptionStatus();
      if (_hasSubscription) return true;
      if (_audioPlayer.playing) await _audioPlayer.pause();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('اشترك لتتمكن من التشغيل في نافذة منبثقة.'),
          ),
        );
        if (!_popupSheetShown) {
          _popupSheetShown = true;
          unawaited(
            NovelSubscriptionSheet.show(
              context,
              message:
                  'اشترك لتتمكن من التشغيل في نافذة منبثقة وفتح جميع المزايا.',
            ).whenComplete(() => _popupSheetShown = false),
          );
        }
      }
      return false;
    } on PlatformException catch (error, stackTrace) {
      AppLogger.log(
        'Unable to verify podcast window mode',
        name: 'PODCAST_PLAYBACK',
        error: error,
        stackTrace: stackTrace,
      );
      if (_audioPlayer.playing) await _audioPlayer.pause();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر التحقق من وضع النافذة، وتم إيقاف التشغيل.'),
          ),
        );
      }
      return false;
    }
  }

  Future<void> _enableBackgroundPlayback() async {
    if (!_audioPlayer.playing) return;
    await PaymentSettingsService.instance.ensureLoaded();
    if (!PaymentSettingsService.instance.isEnabled) {
      await _handoffToNative();
      return;
    }
    final statusIsFresh =
        _subscriptionCheckedAt != null &&
        DateTime.now().difference(_subscriptionCheckedAt!) <
            const Duration(seconds: 30);
    if (statusIsFresh) {
      if (_hasSubscription) {
        await _handoffToNative();
      } else {
        await _audioPlayer.pause();
        await _setBackgroundPlayback(false);
        _backgroundPromptPending = true;
      }
      return;
    }
    await _refreshSubscriptionStatus();
    if (!mounted || !_audioPlayer.playing) return;
    if (!_hasSubscription) {
      await _audioPlayer.pause();
      await _setBackgroundPlayback(false);
      _backgroundPromptPending = true;
      return;
    }
    await _handoffToNative();
  }

  Future<void> _handoffToNative() {
    final ongoing = _nativeHandoffFuture;
    if (ongoing != null) return ongoing;
    if (kIsWeb ||
        !Platform.isAndroid ||
        _nativePlaybackActive ||
        !_audioPlayer.playing)
      return Future<void>.value();
    final future = _performNativeHandoff();
    _nativeHandoffFuture = future;
    return future.whenComplete(() {
      if (identical(_nativeHandoffFuture, future)) {
        _nativeHandoffFuture = null;
      }
    });
  }

  Future<void> _performNativeHandoff() async {
    final quotaStatus = await _quota.loadStatus();
    if (!quotaStatus.allowed || quotaStatus.limitSeconds != null) {
      await _audioPlayer.pause();
      _quotaTimer?.cancel();
      _quotaTimer = null;
      return;
    }
    final url = widget.episode.audioUrl.trim().replaceAll(' ', '%20');
    if (!url.startsWith('https://') && !url.startsWith('http://')) return;
    try {
      _nativePlaybackActive = true;
      await _playbackChannel.invokeMethod<void>('handoff', {
        'title': widget.episode.title,
        'episodeId': widget.episode.id,
        'url': url,
        'positionMs': _audioPlayer.position.inMilliseconds,
        'requestedAtMs': DateTime.now().millisecondsSinceEpoch,
      });
      await _audioPlayer.pause();
    } catch (_) {
      _nativePlaybackActive = false;
    }
  }

  Future<void> _resumeFromBackground() async {
    if (!_nativePlaybackActive) return;
    final isNativePlaybackActive =
        await _playbackChannel.invokeMethod<bool>('isActive') ?? false;
    if (!isNativePlaybackActive) {
      _nativePlaybackActive = false;
      final mediaId = await _playbackChannel.invokeMethod<String>('mediaId');
      if (mediaId == widget.episode.id) {
        final stoppedPosition =
            await _playbackChannel.invokeMethod<int>('position') ?? 0;
        final position = Duration(milliseconds: stoppedPosition);
        _currentSeconds = position.inMilliseconds / 1000.0;
        _currentSecondsNotifier.value = _currentSeconds;
        await _audioPlayer.seek(position);
        unawaited(_savePodcastState());
      }
      return;
    }
    final nativeIsPlaying =
        await _playbackChannel.invokeMethod<bool>('isPlaying') ?? false;
    final position = await _playbackChannel.invokeMethod<int>('position') ?? 0;
    _currentSeconds = position / 1000.0;
    _currentSecondsNotifier.value = _currentSeconds;
    await _audioPlayer.seek(Duration(milliseconds: position));
    if (!nativeIsPlaying) {
      await _setBackgroundPlayback(false);
      _nativePlaybackActive = false;
      unawaited(_savePodcastState());
      return;
    }
    await _setBackgroundPlayback(false);
    _nativePlaybackActive = false;
    if (mounted) {
      await AudioPlaybackCoordinator.claim(_audioOwner);
      unawaited(_savePodcastState());
      unawaited(_audioPlayer.play());
    }
  }

  Future<void> _setBackgroundPlayback(bool playing) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _playbackChannel.invokeMethod<void>(
        playing ? 'start' : 'stop',
        playing ? {'title': widget.episode.title} : null,
      );
    } on PlatformException catch (error, stackTrace) {
      AppLogger.log(
        'Unable to update podcast background playback',
        name: 'PODCAST_PLAYBACK',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر تفعيل التشغيل في الخلفية.')),
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AudioPlaybackCoordinator.unregister(_audioOwner);
    _quotaTimer?.cancel();
    _savePodcastStateTimer?.cancel();
    unawaited(_savePodcastState());
    _stopPlaybackAccessMonitor();
    final shouldHandoff =
        !_nativePlaybackActive &&
        _audioPlayer.playing &&
        (_hasSubscription || !PaymentSettingsService.instance.isEnabled);
    if (shouldHandoff || _nativeHandoffFuture != null) {
      final handoff = _nativeHandoffFuture ?? _handoffToNative();
      unawaited(handoff.whenComplete(() => _audioPlayer.dispose()));
    } else {
      if (!_nativePlaybackActive) {
        unawaited(_setBackgroundPlayback(false));
      }
      _audioPlayer.dispose();
    }
    _stopListeningMilestoneTimer();
    unawaited(_saveListeningMilestoneProgress());
    _posSub?.cancel();
    _stateSub?.cancel();
    _durationSub?.cancel();
    _currentSecondsNotifier.dispose();
    unawaited(_ambienceController.dispose());
    _wordPlayer.dispose();
    super.dispose();
  }

  Future<void> _loadListeningMilestone() async {
    try {
      _listeningProgressScope ??=
          'podcast:${_novelsRepo.currentUserId ?? 'guest'}';
      final milestone = await _preferences.loadListeningMilestone(
        scope: _listeningProgressScope,
      );
      if (!mounted) return;
      _milestoneListeningSeconds = milestone.seconds;
      _lastRewardedListeningMilestoneSeconds = milestone.rewardedSeconds;
      _listeningMilestoneLoaded = true;
      if (_isPlaying) _startListeningMilestoneTimer();
    } catch (error, stackTrace) {
      _listeningMilestoneLoaded = true;
      AppLogger.log(
        'Unable to load podcast listening milestones',
        name: 'PODCAST_PROGRESS',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void _startListeningMilestoneTimer() {
    if (!_listeningMilestoneLoaded || _milestoneTimer != null) return;
    _milestoneTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_audioPlayer.playing) return;
      _milestoneListeningSeconds++;
      final nextMilestone = _nextListeningMilestoneAfter(
        _milestoneListeningSeconds - 1,
      );
      if (_milestoneListeningSeconds >= nextMilestone) {
        setState(() {
          _listeningCelebrationMessage =
              'أحسنت! استمعت لمدة ${_formatListeningDuration(nextMilestone)}.';
          _showListeningCelebration = true;
        });
        unawaited(_processListeningMilestoneRewards());
      }
      if (_milestoneListeningSeconds % 5 == 0) {
        unawaited(_saveListeningMilestoneProgress());
      }
    });
  }

  void _stopListeningMilestoneTimer() {
    _milestoneTimer?.cancel();
    _milestoneTimer = null;
  }

  Future<void> _processListeningMilestoneRewards() async {
    if (!_listeningMilestoneLoaded || _listeningMilestoneRewardInProgress) {
      return;
    }
    _listeningMilestoneRewardInProgress = true;
    try {
      while (true) {
        final milestone = _nextListeningMilestoneAfter(
          _lastRewardedListeningMilestoneSeconds,
        );
        if (milestone > _milestoneListeningSeconds) return;
        if (_novelsRepo.currentUserId == null) {
          _lastRewardedListeningMilestoneSeconds = milestone;
          await _saveListeningMilestoneProgress();
          continue;
        }
        final reward = await _novelsRepo.awardNovelProgressPoints(
          eventType: 'listening',
          reference: milestone.toString(),
        );
        _listeningRewardFailureNotified = false;
        _lastRewardedListeningMilestoneSeconds = milestone;
        await _saveListeningMilestoneProgress();
        if (mounted && reward.awarded) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'أحسنت! حصلت على ${reward.pointsAwarded} نقطة للاستماع.',
              ),
            ),
          );
        }
      }
    } catch (error, stackTrace) {
      AppLogger.log(
        'Unable to award podcast listening milestone points',
        name: 'PODCAST_PROGRESS',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted && !_listeningRewardFailureNotified) {
        _listeningRewardFailureNotified = true;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر تسجيل نقاط الاستماع الآن. يمكنك متابعة الاستماع.',
            ),
          ),
        );
      }
    } finally {
      _listeningMilestoneRewardInProgress = false;
    }
  }

  Future<void> _saveListeningMilestoneProgress() async {
    if (!_listeningMilestoneLoaded) return;
    try {
      await _preferences.saveListeningMilestone(
        celebrated: _milestoneListeningSeconds >= 60,
        seconds: _milestoneListeningSeconds,
        rewardedSeconds: _lastRewardedListeningMilestoneSeconds,
        scope: _listeningProgressScope,
      );
    } catch (error, stackTrace) {
      AppLogger.log(
        'Unable to save podcast listening milestones',
        name: 'PODCAST_PROGRESS',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  int _nextListeningMilestoneAfter(int seconds) {
    if (seconds < 60) return 60;
    if (seconds < 180) return 180;
    if (seconds < 300) return 300;
    if (seconds < 3600) return ((seconds ~/ 300) + 1) * 300;
    if (seconds < 86400) {
      return 3600 + (((seconds - 3600) ~/ 1800) + 1) * 1800;
    }
    return ((seconds ~/ 86400) + 1) * 86400;
  }

  String _formatListeningDuration(int seconds) {
    final minutes = seconds ~/ 60;
    if (minutes < 60) return '$minutes دقيقة';
    final hours = minutes ~/ 60;
    final remainingMinutes = minutes % 60;
    if (remainingMinutes == 0) return '$hours ساعة';
    return '$hours ساعة و$remainingMinutes دقيقة';
  }

  int get _availablePdfCount => widget.episode.pdfAttachments.length;
  int get _availableExamCount =>
      widget.episode.exams.length + _localExams.length;

  void _openResources() {
    PodcastResourcesSheet.show(
      context,
      episode: widget.episode,
      localExams: _localExams,
    );
  }

  void _translateSelectedPhrase(String phrase, String sentenceContext) {
    if (phrase.trim().isEmpty || !mounted) return;
    _openWordModal(phrase, null, GlobalKey(), sentenceContext, isPhrase: true);
  }

  Future<void> _togglePlayPause() async {
    if (_audioPlayer.playing) {
      await _audioPlayer.pause();
      _quotaTimer?.cancel();
      _quotaTimer = null;
    } else {
      if (!await _verifyWindowAccess()) return;
      final initialQuota = await _quota.loadStatus();
      if (!initialQuota.allowed) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('انتهت حصة الاستماع الحالية.')),
          );
        }
        return;
      }
      if (_audioPlayer.processingState == ProcessingState.completed) {
        await _audioPlayer.seek(Duration.zero);
      }
      _quotaTimer ??= Timer.periodic(const Duration(seconds: 10), (_) async {
        if (!await _checkPlaybackWindowMode()) return;
        final status = await _quota.consumeSeconds(10);
        if (!status.allowed && mounted) {
          await _audioPlayer.pause();
          _quotaTimer?.cancel();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('انتهت حصة الاستماع الحالية.')),
          );
        }
      });
      unawaited(
        AudioPlaybackCoordinator.claim(_audioOwner).then((_) {
          if (mounted) return _audioPlayer.play();
        }),
      );
    }
  }

  void _seekBy(int seconds) {
    final target = (_currentSeconds + seconds).clamp(
      0.0,
      _totalDurationSeconds.toDouble(),
    );
    _audioPlayer.seek(Duration(seconds: target.toInt()));
  }

  Future<void> _setPlaybackSpeed(double speed) async {
    setState(() => _playbackSpeed = speed);
    await _audioPlayer.setSpeed(speed);
  }

  void _openWordModal(
    String rawWord,
    NovelWord? dictWord,
    GlobalKey wordKey,
    String sentenceContext, {
    bool isPhrase = false,
  }) {
    final cleanWord = rawWord
        .replaceAll('\u2019', "'")
        .replaceAll(RegExp(r"[^A-Za-z0-9\u0600-\u06FF-'\s]"), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleanWord.isEmpty) return;

    var wordObj =
        dictWord ??
        NovelWord(
          word: cleanWord,
          arabicMeaning: 'جاري البحث عن المعنى...',
          contextMeaning: '',
          transcription: '/$cleanWord/',
        );
    final Future<NovelWord?>? lookupFuture;
    if (isPhrase) {
      lookupFuture = PodcastTranslationService.instance
          .translateTextFree(cleanWord)
          .then<NovelWord?>((translation) {
            final meaning = translation.trim();
            if (meaning.isEmpty) return null;
            return NovelWord(
              word: cleanWord,
              arabicMeaning: meaning,
              contextMeaning: meaning,
              transcription: '',
            );
          });
    } else {
      lookupFuture = dictWord == null
          ? _novelsRepo.findWord(widget.episode.id, cleanWord)
          : null;
    }

    showDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (dialogContext) {
        final renderObject = wordKey.currentContext?.findRenderObject();
        final box = renderObject is RenderBox ? renderObject : null;
        final origin = box?.localToGlobal(Offset.zero) ?? const Offset(24, 120);
        final size = MediaQuery.sizeOf(dialogContext);
        final width = math.min(isPhrase ? 500.0 : 340.0, size.width - 24);
        final left = origin.dx.clamp(12.0, size.width - width - 12).toDouble();
        final top = (origin.dy - 210).clamp(48.0, size.height - 420).toDouble();

        bool isPronouncing = false;
        bool isSaved = false;
        bool isMeaningReady = dictWord != null;

        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final otherMeanings = alternativeWordMeanings(wordObj);

            return Stack(
              children: [
                if (lookupFuture != null)
                  FutureBuilder<NovelWord?>(
                    future: lookupFuture,
                    builder: (context, snapshot) {
                      if (snapshot.hasData &&
                          snapshot.data != null &&
                          !identical(wordObj, snapshot.data)) {
                        wordObj = snapshot.data!;
                        isMeaningReady = true;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (ctx.mounted) setDialogState(() {});
                        });
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.pop(dialogContext),
                    child: const SizedBox.expand(),
                  ),
                ),
                DraggableResizableCard(
                  initialLeft: left,
                  initialTop: top,
                  initialWidth: width,
                  initialMaxHeight: math.min(
                    size.height * (isPhrase ? 0.78 : 0.72),
                    isPhrase ? 620.0 : 540.0,
                  ),
                  title: isPhrase
                      ? '\u0645\u0639\u0646\u0649 \u0627\u0644\u0639\u0628\u0627\u0631\u0629'
                      : '\u0645\u0639\u0646\u0649 \u0627\u0644\u0643\u0644\u0645\u0629',
                  onClose: () => Navigator.pop(dialogContext),
                  child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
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
                            if (wordObj.partOfSpeech != null &&
                                wordObj.partOfSpeech!.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(
                                    alpha: 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  _podcastPosLabel(wordObj.partOfSpeech!),
                                  style: const TextStyle(
                                    fontFamily: 'IBM',
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            ],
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
                                '${entry.key.isEmpty ? '' : '${_podcastPosLabel(entry.key)}: '}'
                                '${entry.value.join('، ')}',
                                style: const TextStyle(
                                  color: Color(0xff52606D),
                                  fontSize: 13,
                                  fontFamily: 'IBM',
                                ),
                              ),
                            ),
                        ],
                        const SizedBox(height: 8),
                        WordReasonContextCard(
                          queryText: cleanWord,
                          sentenceContext: sentenceContext,
                          preloadedMeaning:
                              wordObj.arabicMeaning == 'جاري البحث عن المعنى...'
                              ? null
                              : primaryWordMeaning(wordObj),
                        ),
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
                        const SizedBox(height: 8),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            _WordActionButton(
                              tooltip: 'استمع للنطق',
                              icon: isPronouncing
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.primary,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.volume_up_rounded,
                                      color: AppColors.primary,
                                      size: 20,
                                    ),
                              onTap: isPronouncing
                                  ? null
                                  : () async {
                                      setDialogState(
                                        () => isPronouncing = true,
                                      );
                                      try {
                                        await _playGoogleTts(cleanWord);
                                      } finally {
                                        if (ctx.mounted) {
                                          setDialogState(
                                            () => isPronouncing = false,
                                          );
                                        }
                                      }
                                    },
                            ),
                            const SizedBox(width: 6),
                            _WordActionButton(
                              tooltip: 'حفظ الكلمة',
                              icon: Icon(
                                isSaved
                                    ? Icons.bookmark_added_rounded
                                    : Icons.bookmark_add_outlined,
                                color: isSaved
                                    ? const Color(0xFF059669)
                                    : AppColors.primary,
                                size: 20,
                              ),
                              onTap: isSaved || !isMeaningReady
                                  ? null
                                  : () async {
                                      try {
                                        await _novelsRepo.saveWord(
                                          novelId: widget.episode.id,
                                          word: wordObj,
                                          novelTitle: widget.episode.title,
                                          chapterNumber: 1,
                                        );
                                        if (ctx.mounted) {
                                          setDialogState(() => isSaved = true);
                                        }
                                      } catch (e) {
                                        if (mounted) {
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            SnackBar(
                                              content: Text(e.toString()),
                                              behavior:
                                                  SnackBarBehavior.floating,
                                            ),
                                          );
                                        }
                                      }
                                    },
                            ),
                            const SizedBox(width: 6),
                            _WordActionButton(
                              tooltip: 'مكتبة الكلمات المحفوظة',
                              icon: const Icon(
                                Icons.collections_bookmark_rounded,
                                color: AppColors.primary,
                                size: 20,
                              ),
                              onTap: () {
                                Navigator.pop(dialogContext);
                                NovelSavedWordsScreen.open(context);
                              },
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

  String _podcastPosLabel(String partOfSpeech) =>
      switch (partOfSpeech.toLowerCase()) {
        'noun' => 'اسم',
        'verb' => 'فعل',
        'adjective' => 'صفة',
        'adverb' => 'حال',
        'pronoun' => 'ضمير',
        'preposition' => 'حرف جر',
        'conjunction' => 'حرف عطف',
        'interjection' => 'تعجب',
        _ => partOfSpeech,
      };

  Future<void> _playGoogleTts(String word) async {
    await _wordPlayer.stop();
    final url =
        'https://translate.google.com/translate_tts?ie=UTF-8&client=tw-ob&tl=en&q=${Uri.encodeComponent(word)}';
    await _wordPlayer.setUrl(url);
    await _wordPlayer.play();
  }

  String _formatTime(double sec) {
    final s = sec.toInt();
    final m = s ~/ 60;
    final r = s % 60;
    return '$m:${r.toString().padLeft(2, '0')}';
  }

  Future<bool> _confirmBackgroundExit() async {
    if (!_audioPlayer.playing) return true;
    await PaymentSettingsService.instance.ensureLoaded();
    if (!PaymentSettingsService.instance.isEnabled) {
      return true;
    }
    final statusIsFresh =
        _subscriptionCheckedAt != null &&
        DateTime.now().difference(_subscriptionCheckedAt!) <
            const Duration(seconds: 30);
    if (!statusIsFresh) await _refreshSubscriptionStatus();
    if (_hasSubscription) {
      return true;
    }
    if (!mounted) return true;
    await _showBackgroundPrompt();
    return true;
  }

  Future<void> _showBackgroundPrompt() async {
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

  @override
  Widget build(BuildContext context) {
    final isDark =
        ThemeData.estimateBrightnessForColor(_theme.pageColor) ==
        Brightness.dark;

    return WillPopScope(
      onWillPop: _confirmBackgroundExit,
      child: Scaffold(
        backgroundColor: _theme.pageColor,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          leading: IconButton(
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              color: _theme.textColor,
              size: 20,
            ),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.episode.title,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.left,
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: _theme.textColor,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          actions: [
            if (widget.episode.videoSegments.isNotEmpty)
              IconButton(
                tooltip: _showVideo ? 'إلغاء ظهور الفيديو' : 'عرض الفيديو',
                icon: Icon(
                  _showVideo
                      ? Icons.videocam_rounded
                      : Icons.videocam_off_outlined,
                  color: _showVideo
                      ? AppColors.primary
                      : _theme.textColor.withValues(alpha: 0.5),
                ),
                onPressed: () => setState(() => _showVideo = !_showVideo),
              ),
            IconButton(
              tooltip: 'إعدادات العرض والثيمات',
              icon: Icon(Icons.tune_rounded, color: _theme.textColor),
              onPressed: () => PodcastSettingsSheet.show(
                context,
                currentTheme: _theme,
                englishFontSize: _englishFontSize,
                arabicFontSize: _arabicFontSize,
                showTranslation: _showTranslation,
                showVideo: _showVideo,
                onThemeChanged: (t) {
                  setState(() => _theme = t);
                  _schedulePodcastStateSave();
                },
                onEnglishFontSizeChanged: (s) =>
                    setState(() => _englishFontSize = s),
                onArabicFontSizeChanged: (s) =>
                    setState(() => _arabicFontSize = s),
                onShowTranslationChanged: (val) =>
                    setState(() => _showTranslation = val),
                onShowVideoChanged: (val) => setState(() => _showVideo = val),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Column(
                children: [
                  // Middle News-Broadcast Teleprompter & Video Area with Draggable Ambient Mixer
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ValueListenableBuilder<double>(
                          valueListenable: _currentSecondsNotifier,
                          builder: (context, currentSec, _) {
                            return Stack(
                              fit: StackFit.expand,
                              children: [
                                // if (widget.episode.isAudiobook)
                                //   Positioned.fill(
                                //     child: AudiobookVinylStage(
                                //       title: widget.episode.title,
                                //       host: widget.episode.host,
                                //       coverUrl: widget.episode.coverUrl,
                                //       isPlaying: _isPlaying,
                                //       pageColor: _theme.pageColor,
                                //       accentColor: _theme.highlightColor,
                                //     ),
                                //   ),
                                // Video Backdrop (News style: video on right with smooth gradient blend)
                                if (!widget.episode.isAudiobook && _showVideo)
                                  RepaintBoundary(
                                    child: PodcastVideoBackdrop(
                                      currentSeconds: currentSec,
                                      isPlaying: _isPlaying,
                                      videoSegments:
                                          widget.episode.videoSegments,
                                      pageColor: _theme.pageColor,
                                      fallbackCoverUrl: widget.episode.coverUrl,
                                    ),
                                  ),

                                // Watermark App Logo (matches novel reader style)
                                // if (!widget.episode.isAudiobook)
                                IgnorePointer(
                                  child: Center(
                                    child: Image.asset(
                                      'assets/image/haiba_without_bg.png',
                                      width: 130.w,
                                      color: Colors.white.withValues(
                                        alpha: .08,
                                      ),
                                      colorBlendMode: BlendMode.modulate,
                                    ),
                                  ),
                                ),

                                // Synchronized Teleprompter Text Overlay on left
                                if (!widget.episode.isAudiobook ||
                                    widget.episode.text.trim().isNotEmpty ||
                                    widget.episode.textFileUrl
                                            ?.trim()
                                            .isNotEmpty ==
                                        true)
                                  RepaintBoundary(
                                    child: PodcastTeleprompterText(
                                      episode: widget.episode,
                                      currentSeconds: currentSec,
                                      totalDurationSeconds:
                                          _totalDurationSeconds,
                                      isPlaying: _isPlaying,
                                      englishFontSize: _englishFontSize,
                                      arabicFontSize: _arabicFontSize,
                                      textColor: _theme.textColor,
                                      highlightColor: _theme.highlightColor,
                                      pageColor: _theme.pageColor,
                                      showTranslation: _showTranslation,
                                      preferGeminiTranslation: true,
                                      onWordTap: _openWordModal,
                                      onTranslatePhrase:
                                          _translateSelectedPhrase,
                                      onLineTap: (targetSec) {
                                        _audioPlayer.seek(
                                          Duration(seconds: targetSec.toInt()),
                                        );
                                      },
                                    ),
                                  ),
                                if (_errorMessage != null)
                                  Center(
                                    child: Container(
                                      padding: const EdgeInsets.all(16),
                                      margin: const EdgeInsets.all(24),
                                      decoration: BoxDecoration(
                                        color: AppColors.error.withValues(
                                          alpha: 0.9,
                                        ),
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Text(
                                        _errorMessage!,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontFamily: 'IBM',
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),

                        // Floating Draggable Ambient Sounds Mixer (matches Novel Reader UI/UX)
                        PodcastAmbientMixerOverlay(
                          controller: _ambienceController,
                          isDark: isDark,
                        ),
                        if (_availableExamCount > 0 || _availablePdfCount > 0)
                          Positioned(
                            right: 16.w,
                            bottom: 18.h,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_availableExamCount > 0) ...[
                                  FloatingActionButton.small(
                                    heroTag:
                                        'podcast-exams-${widget.episode.id}',
                                    tooltip: 'اختبارات الحلقة',
                                    backgroundColor: const Color(0xFF10B981),
                                    foregroundColor: Colors.white,
                                    onPressed: _openResources,
                                    child: const Icon(Icons.quiz_rounded),
                                  ),
                                  SizedBox(height: 10.h),
                                ],
                                if (_availablePdfCount > 0)
                                  FloatingActionButton.small(
                                    heroTag:
                                        'podcast-pdfs-${widget.episode.id}',
                                    tooltip: 'ملفات PDF للحلقة',
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: Colors.white,
                                    onPressed: _openResources,
                                    child: const Icon(
                                      Icons.picture_as_pdf_rounded,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),

                  // Bottom Collapsible Audio Controls with Waves
                  _buildAudiobookControls(isDark),
                ],
              ),
              if (_showListeningCelebration)
                FirstMinuteCelebrationOverlay(
                  message: _listeningCelebrationMessage,
                  onCompleted: () {
                    if (mounted) {
                      setState(() => _showListeningCelebration = false);
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAudiobookControls(bool isDark) {
    final playerBg = isDark
        ? const Color(0xFF1E293B)
        : Colors.white.withValues(alpha: 0.95);
    final controlColor = isDark ? Colors.white : AppColors.textPrimary;

    return Container(
      decoration: BoxDecoration(
        color: playerBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.08),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      padding: EdgeInsets.symmetric(
        horizontal: 20.w,
        vertical: _isControlsExpanded ? 12.h : 8.h,
      ),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Collapse / Expand Handle Bar Pill (Tap to toggle)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () =>
                  setState(() => _isControlsExpanded = !_isControlsExpanded),
              child: Padding(
                padding: EdgeInsets.only(bottom: 6.h, top: 2.h),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 42.w,
                      height: 4.5.h,
                      decoration: BoxDecoration(
                        color: controlColor.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(3.r),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Professional Audio Wave Visualizer (Always visible, even when collapsed)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (!_isControlsExpanded) {
                  setState(() => _isControlsExpanded = true);
                }
              },
              child: RepaintBoundary(
                child: PodcastWaveVisualizer(
                  isPlaying: _isPlaying,
                  height: _isControlsExpanded ? 36.h : 44.h,
                  waveColor: _theme.highlightColor != const Color(0xFFFFE28A)
                      ? _theme.highlightColor
                      : const Color(0xFF6366F1),
                  secondaryColor: const Color(0xFFA855F7),
                ),
              ),
            ),

            if (_isControlsExpanded) ...[
              SizedBox(height: 8.h),

              // Scrubber Slider & Timers (driven by ValueListenableBuilder for 60fps smoothness)
              ValueListenableBuilder<double>(
                valueListenable: _currentSecondsNotifier,
                builder: (context, currentSec, _) {
                  final progressVal = _totalDurationSeconds > 0
                      ? (currentSec / _totalDurationSeconds).clamp(0.0, 1.0)
                      : 0.0;

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3.5,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 14,
                          ),
                          activeTrackColor: AppColors.primary,
                          inactiveTrackColor: isDark
                              ? Colors.white24
                              : Colors.black12,
                          thumbColor: AppColors.primary,
                        ),
                        child: Slider(
                          value: progressVal,
                          onChanged: (val) {
                            final target = val * _totalDurationSeconds;
                            _audioPlayer.seek(
                              Duration(seconds: target.toInt()),
                            );
                          },
                        ),
                      ),

                      // Time Progress Indicators
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10.w),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _formatTime(currentSec),
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w600,
                                color: controlColor.withValues(alpha: 0.7),
                              ),
                            ),
                            Text(
                              _formatTime(_totalDurationSeconds.toDouble()),
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w600,
                                color: controlColor.withValues(alpha: 0.7),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
              SizedBox(height: 10.h),

              // Main Controls Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  // Playback speed menu
                  PopupMenuButton<double>(
                    tooltip: 'سرعة التشغيل',
                    initialValue: _playbackSpeed,
                    onSelected: (speed) => unawaited(_setPlaybackSpeed(speed)),
                    itemBuilder: (context) => [
                      for (final speed in const [
                        0.25,
                        0.5,
                        0.75,
                        1.0,
                        1.25,
                        1.5,
                        1.75,
                        2.0,
                      ])
                        PopupMenuItem<double>(
                          value: speed,
                          child: Text(
                            '${speed}x',
                            style: const TextStyle(fontFamily: 'IBM'),
                          ),
                        ),
                    ],
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10.w,
                        vertical: 6.h,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white12
                            : Colors.black.withAlpha(12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${_playbackSpeed}x',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w800,
                          color: controlColor,
                        ),
                      ),
                    ),
                  ),

                  // Skip -10s
                  IconButton(
                    icon: Icon(
                      Icons.replay_10_rounded,
                      color: controlColor,
                      size: 28.sp,
                    ),
                    onPressed: () => _seekBy(-10),
                  ),

                  // Play / Pause Glowing Button
                  GestureDetector(
                    onTap: _isLoading ? null : _togglePlayPause,
                    child: Container(
                      width: 58.w,
                      height: 58.w,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(
                              0xFF6366F1,
                            ).withValues(alpha: 0.45),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Center(
                        child: _isLoading
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2.5,
                                ),
                              )
                            : Icon(
                                _isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 34.sp,
                              ),
                      ),
                    ),
                  ),

                  // Skip +10s
                  IconButton(
                    icon: Icon(
                      Icons.forward_10_rounded,
                      color: controlColor,
                      size: 28.sp,
                    ),
                    onPressed: () => _seekBy(10),
                  ),

                  // Saved Words Shortcut
                  IconButton(
                    tooltip: 'الكلمات',
                    icon: Icon(
                      Icons.collections_bookmark_outlined,
                      color: controlColor,
                      size: 24.sp,
                    ),
                    onPressed: () => NovelSavedWordsScreen.open(context),
                  ),
                ],
              ),
              SizedBox(height: 6.h),
            ],
          ],
        ),
      ),
    );
  }
}

/// A compact circular icon action button used inside the word popup card.
class _WordActionButton extends StatelessWidget {
  const _WordActionButton({
    required this.icon,
    required this.onTap,
    this.tooltip = '',
  });

  final Widget icon;
  final VoidCallback? onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Center(child: icon),
        ),
      ),
    );
  }
}
