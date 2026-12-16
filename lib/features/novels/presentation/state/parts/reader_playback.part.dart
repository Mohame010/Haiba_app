part of '../novel_reader_state.dart';

extension _ReaderPlayback on NovelReaderState {
  bool get _isNovelPlaybackCompleted {
    if (_novelCompleted) return true;

    final novel = _novel;
    final chapter = _chapter;
    if (novel == null || chapter == null || novel.chapters.isEmpty) {
      return false;
    }

    final isLastChapter = novel.chapters.last.id == chapter.id;
    final isLastSpeechSegment =
        _speechChunks.isNotEmpty &&
        _speechSegmentIndex == _speechChunks.length - 1;
    return isLastChapter &&
        isLastSpeechSegment &&
        _player.processingState == just_audio.ProcessingState.completed;
  }

  Future<void> _prepareAndPlay({bool fromBeginning = false}) async {
    final chapter = _chapter;
    final novel = _novel;
    if (chapter == null || novel == null || _modelLoading) return;

    // ── Try server pre-generated audio first (instant, no TTS needed) ──
    if (chapter.hasRecordedAudioConfigured) {
      _updateState(() {
        _modelLoading = true;
        _downloadProgress = null;
      });
      try {
        final loaded = await _tryPreGeneratedAudio(chapter);
        if (loaded && mounted) {
          if (!chapter.hasTextSynchronization) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'المزامنة النصية غير متوفرة لهذا الفصل؛ يمكنك الاستماع للصوت.',
                ),
              ),
            );
          }
          final savedMs = fromBeginning ? 0 : _position.inMilliseconds;
          await _playCurrentSpeechSegment(
            position:
                savedMs > 0 &&
                    savedMs < _speechSegments.first.duration.inMilliseconds
                ? Duration(milliseconds: savedMs)
                : null,
          );
          return;
        }
      } catch (error, stackTrace) {
        AppLogger.log(
          'تعذر تشغيل الصوت المسجل للرواية',
          name: 'NOVEL_AUDIO',
          error: error,
          stackTrace: stackTrace,
        );
      } finally {
        if (mounted) {
          _updateState(() {
            _modelLoading = false;
            _downloadProgress = null;
          });
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر تجهيز الصوت لهذا الفصل. حاول مرة أخرى بعد قليل.',
            ),
          ),
        );
      }
      return;
    }

    // ── Fallback to local tiny-voca-english ONNX TTS when server audio is unavailable ──
    if (chapter.text.trim().isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('لا يتوفر نص للقراءة في هذا الفصل.')),
        );
      }
      return;
    }

    _updateState(() {
      _modelLoading = true;
      _localTtsPreparing = true;
      _downloadProgress = null;
    });
    try {
      final prepared = await _prepareLocalTtsChapter(
        chapter,
        fromBeginning: fromBeginning,
      );
      if (prepared && mounted) {
        _updateState(() {
          _modelLoading = false;
          _localTtsPreparing = false;
          _downloadProgress = null;
        });
        final offset = _speechSegmentOffsets.isNotEmpty
            ? _speechSegmentOffsets[_speechSegmentIndex]
            : Duration.zero;
        final localPos = _position > offset ? _position - offset : null;
        await _playCurrentSpeechSegment(position: localPos);
        return;
      }
    } catch (error, stackTrace) {
      AppLogger.log(
        'تعذر تشغيل النطق المحلي للرواية (tiny-voca-english)',
        name: 'NOVEL_AUDIO',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      if (mounted) {
        _updateState(() {
          _modelLoading = false;
          _localTtsPreparing = false;
          _downloadProgress = null;
        });
      }
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر تجهيز النطق المحلي لهذا الفصل. حاول مرة أخرى.'),
        ),
      );
    }
  }

  Future<void> _toggleAudio() async {
    if (_audioToggleInProgress) return;
    _audioToggleInProgress = true;
    try {
      await _toggleAudioSafely();
    } finally {
      _audioToggleInProgress = false;
    }
  }

  Future<void> _toggleAudioSafely() async {
    if (_isNovelPlaybackCompleted) {
      await _restartNovel();
      return;
    }
    if (!_player.playing &&
        !await _verifyNovelWindowAccess(checkWhenPaused: true)) {
      return;
    }
    if (_player.playing) {
      await _player.pause();
      return;
    }
    if (_modelLoading) return;
    if (_usageLoading) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('جارٍ التحقق من وقت الاستماع الأسبوعي')),
      );
      return;
    }
    try {
      final status = await _quota.loadStatus();
      if (!mounted) return;
      _updateState(() {
        _hasSubscription = status.hasSubscription;
        _listeningSeconds = status.secondsUsed;
      });
      if (!status.allowed ||
          (status.limitSeconds != null &&
              status.secondsUsed >= status.limitSeconds!)) {
        _showPaywall('انتهت حصة الاستماع الحالية.');
        return;
      }
    } catch (error) {
      await _pauseForQuotaError(error);
      return;
    }
    if (!_hasSubscription &&
        !_player.playing &&
        _listeningSeconds >= NovelListeningQuota.weeklyFreeSeconds) {
      _showPaywall('انتهت دقائق الاستماع المجانية لهذا الأسبوع (30 دقيقة)');
      return;
    }
    if (_pendingListeningSeconds > 0) {
      await _flushListeningSeconds();
      if (!mounted ||
          (!_hasSubscription &&
              _listeningSeconds >= NovelListeningQuota.weeklyFreeSeconds)) {
        return;
      }
    }
    try {
      if (_speechAudio == null) {
        await _prepareAndPlay();
      } else if (_player.processingState == just_audio.ProcessingState.ready) {
        await AudioPlaybackCoordinator.claim(_audioOwner);
        await _player.play();
      } else {
        await _playCurrentChapter();
      }
      if (mounted) {
        if (_speechSegments.length < _speechChunks.length) {
          unawaited(_prefetchSpeechSegments());
        }
        unawaited(_scrollToCurrentNarrationWord());
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر تشغيل صوت الرواية. حاول مرة أخرى.'),
          ),
        );
      }
    }
  }

  Future<void> _playCurrentChapter() async {
    if (_speechSegments.isEmpty) {
      await _prepareAndPlay();
      return;
    }
    final offset = _speechSegmentOffsets[_speechSegmentIndex];
    final localPosition = _position > offset ? _position - offset : null;
    await _playCurrentSpeechSegment(position: localPosition);
  }

  Future<void> _scrollToCurrentNarrationWord() async {
    var targetStart = _activeWordStart;
    if (targetStart == null) {
      final timestamps =
          _speechAudio?.wordTimestamps ?? const <WordTimestamp>[];
      if (timestamps.isNotEmpty) {
        final seconds =
            _position.inMicroseconds / Duration.microsecondsPerSecond + .15;
        final active = _applySyncOffset(
          _timestampAt(timestamps, seconds),
          timestamps,
        );
        targetStart = active?.start ?? timestamps.first.start;
      }
    }
    if (targetStart == null) return;
    await _scrollToWord(targetStart, allowScrollUp: true);
  }
}
