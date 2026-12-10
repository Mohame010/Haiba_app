part of '../novel_reader_state.dart';

extension _ReaderNavigation on NovelReaderState {
  Future<void> _showPaywall(String message) async {
    final wasSubscriptionRequired = _subscriptionRequired;
    final paid = await NovelSubscriptionSheet.show(context, message: message);
    if (!mounted) return;

    var status = await _quota.loadStatus();
    var hasSub =
        status.hasSubscription ||
        await _repository.hasActiveSubscription().catchError((_) => false);

    // If payment just completed, the backend webhook may take a brief moment
    // to reflect the new subscription row. Retry briefly so the reader
    // unlocks immediately without requiring the user to exit and re-enter.
    if (paid == true && !hasSub) {
      for (var attempt = 0; attempt < 3; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        if (!mounted) return;
        status = await _quota.loadStatus();
        hasSub =
            status.hasSubscription ||
            await _repository.hasActiveSubscription().catchError((_) => false);
        if (hasSub) break;
      }
    }

    if (!mounted) return;
    _updateState(() {
      _hasSubscription = hasSub;
      _listeningSeconds = status.secondsUsed;
      _usageLoading = false;
      if (hasSub) {
        _subscriptionRequired = false;
      }
    });

    if (hasSub) {
      if (wasSubscriptionRequired || _novel == null || _chapter == null) {
        _updateState(() {
          _loading = true;
          _subscriptionRequired = false;
        });
        await _loadNovel();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تم تفعيل اشتراكك بنجاح! يمكنك القراءة والاستماع الآن.',
              style: TextStyle(fontFamily: 'IBM'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _selectChapter(
    NovelChapter chapter, {
    bool autoplay = false,
  }) async {
    if (_switchingChapter || _chapter?.id == chapter.id) return;
    _switchingChapter = true;
    _cancelNextChapterCountdown();
    try {
      await _saveReadingPreferences();
      await _player.stop();
      await _wordPlayer.stop();
      final savedPreferences = await _preferences.load(widget.novelId);
      if (!mounted) return;
      _updateState(() {
        _chapter = chapter;
        _applyBookmarkIndicators(savedPreferences, chapter.id);
        _novelCompleted = false;
        _speechAudio = null;
        _speechSegments.clear();
        _speechSegmentOffsets.clear();
        _speechSegmentSourceOffsets.clear();
        _speechChunks = const [];
        _speechSegmentIndex = 0;
        _position = Duration.zero;
        _duration = Duration.zero;
        _positionNotifier.value = Duration.zero;
        _activeWordStart = null;
        _activeWordEnd = null;
        _evidenceStart = null;
        _evidenceEnd = null;
        _pendingAutoScrollStart = null;
        _highlightedWords.clear();
        _chapterNotes.clear();
        _wordKeys.clear();
      });
      if (_readerScrollController.hasClients) {
        _readerScrollController.jumpTo(0);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _readerScrollController.hasClients) {
          _readerScrollController.jumpTo(0);
        }
      });
      // Try server pre-generated audio first (instant playback).
      final preGenLoaded = await _tryPreGeneratedAudio(chapter);
      if (!preGenLoaded && !chapter.hasRecordedAudioConfigured) {
        final restored = await _restorePreparedChapter(chapter);
        if (!restored) await _restoreChapterAudio(chapter);
      }
      unawaited(_loadAnnotations(chapter.id));
    } finally {
      _switchingChapter = false;
    }
    if (autoplay && mounted) {
      _updatePosition(_position);
      await _toggleAudio();
    }
  }

  Future<void> _restartNovel() async {
    final novel = _novel;
    if (novel == null || novel.chapters.isEmpty) return;
    final firstChapter = novel.chapters.first;
    if (_chapter?.id != firstChapter.id) {
      await _selectChapter(firstChapter, autoplay: false);
    } else {
      await _player.stop();
      _cancelNextChapterCountdown();
    }
    if (!mounted) return;
    _updateState(() {
      _novelCompleted = false;
      _position = Duration.zero;
      _positionNotifier.value = Duration.zero;
      _speechSegmentIndex = 0;
      _activeWordStart = null;
      _activeWordEnd = null;
    });
    if (_readerScrollController.hasClients) {
      _readerScrollController.jumpTo(0);
    }
    await _prepareAndPlay(fromBeginning: true);
  }
}
