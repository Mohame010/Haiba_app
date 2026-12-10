part of '../novel_reader_state.dart';

extension _ReaderListening on NovelReaderState {
  void _onPlayerStateChanged(PlayerState state) {
    if (!mounted) return;
    if (state == PlayerState.playing) {
      _startListeningTimer();
      unawaited(_syncBackgroundPlayback());
    } else {
      _stopListeningTimer();
      unawaited(_flushListeningSeconds());
      unawaited(_saveListeningMilestoneProgress());
      unawaited(_syncBackgroundPlayback());
    }
    _updateState(() {});
  }

  Future<void> _loadListeningMilestone() async {
    try {
      _listeningProgressScope ??= _repository.currentUserId ?? 'guest';
      final milestone = await _preferences.loadListeningMilestone(
        scope: _listeningProgressScope,
      );
      if (!mounted) return;
      _milestoneListeningSeconds = milestone.seconds;
      _lastRewardedListeningMilestoneSeconds = milestone.rewardedSeconds;
      _listeningMilestoneLoaded = true;
      await _processListeningMilestoneRewards();
    } catch (error, stackTrace) {
      _listeningMilestoneLoaded = true;
      AppLogger.log(
        'Unable to load novel listening milestones',
        name: 'NOVEL_PROGRESS',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void _tickListeningMilestone() {
    if (!_listeningMilestoneLoaded) return;
    _milestoneListeningSeconds++;
    final nextMilestone = _nextListeningMilestoneAfter(
      _milestoneListeningSeconds - 1,
    );
    if (_milestoneListeningSeconds >= nextMilestone) {
      _listeningCelebrationMessage =
          'عمرك على هيبة بقى ${_formatListeningDuration(nextMilestone)}!';
      _showFirstMinuteCelebration = true;
      _updateState(() {});
      unawaited(_processListeningMilestoneRewards());
    }
    if (_milestoneListeningSeconds % 5 == 0) {
      unawaited(_saveListeningMilestoneProgress());
    }
    if (_milestoneListeningSeconds % 30 == 0 &&
        _lastRewardedListeningMilestoneSeconds < _milestoneListeningSeconds) {
      unawaited(_processListeningMilestoneRewards());
    }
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
        if (_repository.currentUserId == null) {
          _lastRewardedListeningMilestoneSeconds = milestone;
          await _saveListeningMilestoneProgress();
          continue;
        }
        final reward = await _repository.awardNovelProgressPoints(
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
        'Unable to award novel listening milestone points',
        name: 'NOVEL_PROGRESS',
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
    try {
      await _preferences.saveListeningMilestone(
        celebrated: _milestoneListeningSeconds >= 60,
        seconds: _milestoneListeningSeconds,
        rewardedSeconds: _lastRewardedListeningMilestoneSeconds,
        scope: _listeningProgressScope,
      );
    } catch (error, stackTrace) {
      AppLogger.log(
        'Unable to save novel listening milestones',
        name: 'NOVEL_PROGRESS',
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
    final days = seconds ~/ 86400;
    final hours = (seconds ~/ 3600) % 24;
    final minutes = (seconds ~/ 60) % 60;
    if (days > 0) {
      if (hours == 0 && minutes == 0) {
        if (days == 1) return 'يوم';
        if (days == 2) return 'يومين';
        return '$days أيام';
      }
      if (days == 1 && hours == 12 && minutes == 0) return 'يوم ونصف';
      final remainder = [
        if (hours > 0) _formatArabicCount(hours, 'ساعة', 'ساعتين', 'ساعات'),
        if (minutes > 0)
          _formatArabicCount(minutes, 'دقيقة', 'دقيقتين', 'دقايق'),
      ].join(' و');
      return '${days == 1
          ? 'يوم'
          : days == 2
          ? 'يومين'
          : '$days أيام'} و$remainder';
    }
    if (hours > 0 && minutes == 0) {
      return _formatArabicCount(hours, 'ساعة', 'ساعتين', 'ساعات');
    }
    if (hours > 0) {
      if (minutes == 30) {
        return '${_formatArabicCount(hours, 'ساعة', 'ساعتين', 'ساعات')} ونصف';
      }
      return '${_formatArabicCount(hours, 'ساعة', 'ساعتين', 'ساعات')} و'
          '${_formatArabicCount(minutes, 'دقيقة', 'دقيقتين', 'دقايق')}';
    }
    return _formatArabicCount(minutes, 'دقيقة', 'دقيقتين', 'دقايق');
  }

  String _formatArabicCount(
    int count,
    String singular,
    String dual,
    String plural,
  ) {
    if (count == 1) return singular;
    if (count == 2) return dual;
    if (count <= 10) return '$count $plural';
    return '$count $singular';
  }

  void _startListeningTimer() {
    _listeningTimer ??= Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted) return;
      _tickListeningMilestone();
      _windowModeCheckCountdown--;
      if (_windowModeCheckCountdown <= 0) {
        _windowModeCheckCountdown = 2;
        unawaited(_verifyNovelWindowAccess());
      }
      if (_hasSubscription) {
        _subscriptionCheckCountdown--;
        if (_subscriptionCheckCountdown <= 0) {
          _subscriptionCheckCountdown = 30;
          try {
            final status = await _quota.loadStatus();
            if (!mounted) return;
            _updateState(() {
              _hasSubscription = status.hasSubscription;
              _listeningSeconds = status.secondsUsed;
            });
            if (!status.hasSubscription &&
                status.secondsUsed >= NovelListeningQuota.weeklyFreeSeconds) {
              await _player.pause();
              unawaited(
                _showPaywall(
                  'انتهت دقائق الاستماع المجانية لهذا الأسبوع (30 دقيقة)',
                ),
              );
            }
          } catch (error) {
            await _pauseForQuotaError(error);
          }
        }
        return;
      }
      _pendingListeningSeconds++;
      _updateState(() {});
      if (_pendingListeningSeconds >= 5 ||
          _listeningSeconds + _pendingListeningSeconds >=
              NovelListeningQuota.weeklyFreeSeconds) {
        await _flushListeningSeconds();
      }
    });
  }

  Future<void> _flushListeningSeconds() async {
    if (_quotaWriteInProgress ||
        _pendingListeningSeconds == 0 ||
        _hasSubscription) {
      return;
    }
    _quotaWriteInProgress = true;
    final pending = _pendingListeningSeconds;
    try {
      final status = await _quota.consumeSeconds(pending);
      _pendingListeningSeconds -= pending;
      if (!mounted) return;
      _updateState(() {
        _listeningSeconds = status.secondsUsed;
        _hasSubscription = status.hasSubscription;
      });
      if (!status.allowed ||
          (!status.hasSubscription &&
              status.secondsUsed >= NovelListeningQuota.weeklyFreeSeconds)) {
        await _player.pause();
        unawaited(
          _showPaywall('انتهت دقائق الاستماع المجانية لهذا الأسبوع (30 دقيقة)'),
        );
      }
    } catch (error) {
      _pendingListeningSeconds = pending;
      await _pauseForQuotaError(error);
    } finally {
      _quotaWriteInProgress = false;
    }
  }

  Future<void> _pauseForQuotaError(Object error) async {
    await _player.pause();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تسجيل وقت الاستماع: $error')),
      );
    }
  }

  void _stopListeningTimer() {
    _listeningTimer?.cancel();
    _listeningTimer = null;
  }

  void _startNextChapterCountdown() {
    _chapterCountdownTimer?.cancel();
    final novel = _novel;
    final chapter = _chapter;
    if (novel == null || chapter == null) return;
    final index = novel.chapters.indexWhere((item) => item.id == chapter.id);
    if (index < 0 || index + 1 >= novel.chapters.length || !mounted) return;
    _updateState(() => _chapterCountdown = 2);
    _chapterCountdownTimer = Timer.periodic(const Duration(seconds: 1), (
      timer,
    ) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_chapterCountdown <= 1) {
        timer.cancel();
        _chapterCountdownTimer = null;
        _updateState(() => _chapterCountdown = 0);
        // The countdown is the automatic chapter transition, so continue playback.
        unawaited(_selectChapter(novel.chapters[index + 1], autoplay: true));
      } else {
        _updateState(() => _chapterCountdown--);
      }
    });
  }

  void _cancelNextChapterCountdown() {
    _chapterCountdownTimer?.cancel();
    _chapterCountdownTimer = null;
    if (mounted && _chapterCountdown != 0) {
      _updateState(() => _chapterCountdown = 0);
    }
  }
}
