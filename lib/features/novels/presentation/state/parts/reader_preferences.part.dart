part of '../novel_reader_state.dart';

extension _ReaderPreferences on NovelReaderState {
  Future<void> _loadReadingPreferences() async {
    try {
      final preferences = await _preferences.load(widget.novelId);
      if (!mounted) return;
      if (preferences == null) {
        _updateState(() => _readerTtsModelId = 'tiny_voca');
        return;
      }
      final imagePath = preferences.backgroundPath;
      final imageExists = imagePath != null && await File(imagePath).exists();
      if (!mounted) return;
      final savedPageColor = Color(preferences.pageColor);
      final savedTextColor = Color(preferences.textColor);
      _updateState(() {
        _englishFontSize = preferences.englishFontSize.clamp(8, 36).toDouble();
        _arabicFontSize = preferences.arabicFontSize.clamp(8, 36).toDouble();
        _playbackRate = preferences.playbackRate.clamp(.25, 2).toDouble();
        _wordPlaybackRate = preferences.wordPlaybackRate
            .clamp(.5, 2)
            .toDouble();
        _readerVoiceId = preferences.readerVoiceId == _femaleVoiceId
            ? _femaleVoiceId
            : _maleVoiceId;
        _readerTtsModelId = 'tiny_voca';
        _syncLineOffset = _chapter == null
            ? 0
            : (preferences.chapterSyncOffsets[_chapter!.id] ?? 0);
        _pageColor = savedPageColor;
        _textColor =
            ThemeData.estimateBrightnessForColor(savedPageColor) ==
                ThemeData.estimateBrightnessForColor(savedTextColor)
            ? _foregroundFor(savedPageColor)
            : savedTextColor;
        _highlightColor = Color(preferences.highlightColor);
        _backgroundPath = imageExists ? imagePath : null;
        if (preferences.mixerOffsetX != null &&
            preferences.mixerOffsetY != null) {
          _mixerOffset = Offset(
            preferences.mixerOffsetX!,
            preferences.mixerOffsetY!,
          );
          _mixerPosition.value = _mixerOffset;
        }
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر استعادة إعدادات القراءة: $error')),
        );
      }
    }
  }

  void _schedulePreferencesSave() {
    if (_preferencesSaveTimer?.isActive ?? false) return;
    _preferencesSaveTimer = Timer(const Duration(seconds: 5), () {
      _preferencesSaveTimer = null;
      unawaited(_saveReadingPreferences());
    });
  }

  void _moveMixer(Offset delta) {
    _mixerPosition.value += delta;
    _mixerOffset = _mixerPosition.value;
    _schedulePreferencesSave();
  }

  Future<void> _saveReadingPreferences() async {
    try {
      final previous = await _preferences.load(widget.novelId);
      await _preferences.save(
        widget.novelId,
        NovelReaderPreferences(
          fontSize: _englishFontSize,
          englishFontSize: _englishFontSize,
          arabicFontSize: _arabicFontSize,
          playbackRate: _playbackRate,
          wordPlaybackRate: _wordPlaybackRate,
          readerVoiceId: _readerVoiceId,
          pageColor: _pageColor.toARGB32(),
          textColor: _textColor.toARGB32(),
          backgroundPath: _backgroundPath,
          chapterPositions: {
            ...?previous?.chapterPositions,
            if (_chapter != null) _chapter!.id: _position.inMilliseconds,
          },
          chapterBookmarks: previous?.chapterBookmarks ?? const {},
          lastChapterId: _chapter?.id ?? previous?.lastChapterId,
          selectedEditionLevel: previous?.selectedEditionLevel,
          readerTtsModelId: _readerTtsModelId,
          chapterSyncOffsets: {
            ...?previous?.chapterSyncOffsets,
            if (_chapter != null) _chapter!.id: _syncLineOffset,
          },
          mixerOffsetX: _mixerPosition.value.dx,
          mixerOffsetY: _mixerPosition.value.dy,
          highlightColor: _highlightColor.toARGB32(),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حفظ إعدادات القراءة: $error')),
        );
      }
    }
  }

  Future<void> _loadNovel() async {
    try {
      final hasSubscription = await _repository
          .hasActiveSubscription()
          .catchError((_) => false);
      final savedPreferences = await _preferences.load(widget.novelId);
      final novel = await _repository.fetchNovel(
        widget.novelId,
        editionLevel: savedPreferences?.selectedEditionLevel,
        allowPaidContent: hasSubscription,
      );
      final editionLevels = await _repository.fetchEditionLevels(
        widget.novelId,
      );
      if (!mounted) return;
      final preferredChapter = novel?.chapters
          .where((chapter) => chapter.id == savedPreferences?.lastChapterId)
          .firstOrNull;
      final initialChapter = preferredChapter ?? novel?.chapters.firstOrNull;
      final hasSavedReadingPosition =
          savedPreferences?.lastChapterId != null ||
          (initialChapter != null &&
              (savedPreferences?.chapterPositions[initialChapter.id] ?? 0) > 0);
      _updateState(() {
        _novel = novel;
        _editionLevels = editionLevels.toSet().toList();
        _hasSubscription = hasSubscription;
        _subscriptionRequired =
            novel != null && !novel.isFree && !hasSubscription;
        _chapter = _subscriptionRequired ? null : initialChapter;
        _applyBookmarkIndicators(
          savedPreferences,
          _subscriptionRequired ? null : initialChapter?.id,
        );
        _position = Duration(
          milliseconds: _subscriptionRequired || initialChapter == null
              ? 0
              : (savedPreferences?.chapterPositions[initialChapter.id] ?? 0),
        );
        _positionNotifier.value = _position;
        _syncLineOffset = _subscriptionRequired || initialChapter == null
            ? 0
            : (savedPreferences?.chapterSyncOffsets[initialChapter.id] ?? 0);
        _loading =
            !_subscriptionRequired &&
            initialChapter != null &&
            hasSavedReadingPosition;
        _loadingMessage = hasSavedReadingPosition
            ? 'جارٍ استعادة آخر فصل وموضع قراءة...'
            : 'جارٍ تجهيز محتوى الرواية...';
        _loadError = null;
      });
      if (_chapter != null) {
        if (!hasSavedReadingPosition && _chapter!.hasRecordedAudioConfigured) {
          _updateState(() => _modelLoading = true);
        }
        unawaited(_loadAnnotations(_chapter!.id));
        // Try server pre-generated audio first for instant playback,
        // then fall back to on-device cached audio.
        final preGenLoaded = await _tryPreGeneratedAudio(_chapter!);
        if (!preGenLoaded && !_chapter!.hasRecordedAudioConfigured) {
          await _restoreChapterAudio(_chapter!);
        }
        // Start preparing any later chapters with both text and recorded
        // audio, even when the opening chapter has no recording.
        _startRemainingChaptersPrefetch();
        if (mounted) {
          _updateState(() {
            _modelLoading = false;
            _loading = false;
          });
        }
      }
      unawaited(_refreshSavedWordsCount());
    } catch (error) {
      if (!mounted) return;
      _updateState(() {
        _loading = false;
        _modelLoading = false;
        _loadError = error.toString();
      });
    }
  }

  Future<void> _selectEdition(String level) async {
    if (_novel?.level.toLowerCase() == level.toLowerCase() &&
        ((_novel?.novelTextFileUrl?.trim().isNotEmpty ?? false) ||
            (_novel?.chapters.isNotEmpty ?? false))) {
      final previous = await _preferences.load(widget.novelId);
      if (previous?.selectedEditionLevel == null) return;
      _preferencesSaveTimer?.cancel();
      await _player.stop();
      await _wordPlayer.stop();
      await _preferences.save(
        widget.novelId,
        NovelReaderPreferences.fromMap({
          ...?previous?.toMap(),
          'selectedEditionLevel': null,
          'lastChapterId': null,
        }),
      );
      if (!mounted) return;
      _cancelNextChapterCountdown();
      _updateState(() {
        _loading = true;
        _chapter = null;
        _novel = null;
        _speechAudio = null;
        _loadError = null;
      });
      await _loadNovel();
      return;
    }
    _preferencesSaveTimer?.cancel();
    await _saveReadingPreferences();
    await _player.stop();
    await _wordPlayer.stop();
    final previous = await _preferences.load(widget.novelId);
    await _preferences.save(
      widget.novelId,
      NovelReaderPreferences.fromMap({
        ...?previous?.toMap(),
        'selectedEditionLevel': level,
        'lastChapterId': null,
      }),
    );
    if (!mounted) return;
    _cancelNextChapterCountdown();
    _updateState(() {
      _loading = true;
      _chapter = null;
      _novel = null;
      _speechAudio = null;
      _loadError = null;
    });
    await _loadNovel();
    if (mounted && _readerScrollController.hasClients) {
      _readerScrollController.jumpTo(0);
    }
  }

  Future<void> _refreshSavedWordsCount() async {
    try {
      final count = await _repository.countSavedWords();
      if (mounted) _updateState(() => _savedWordsCount = count);
    } catch (_) {
      // The count is supplementary; the reader remains usable if unavailable.
    }
  }

  Future<void> _loadListeningUsage() async {
    try {
      final status = await _quota.loadStatus();
      _windowSubscriptionCheckedAt = DateTime.now();
      if (mounted) {
        _updateState(() {
          _listeningSeconds = status.secondsUsed;
          _hasSubscription = status.hasSubscription;
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر قراءة حد الاستماع اليومي: $error')),
        );
      }
    } finally {
      if (mounted) _updateState(() => _usageLoading = false);
    }
  }

  Future<void> _loadAnnotations(String chapterId) async {
    if (_novel?.hideChapterTab == true) return;
    try {
      final highlights = await _repository.loadHighlights(chapterId);
      final notes = await _repository.loadNotes(chapterId);
      if (!mounted || _chapter?.id != chapterId) return;
      _updateState(() {
        _highlightedWords
          ..clear()
          ..addAll(highlights.map(_normalizeWord));
        _chapterNotes
          ..clear()
          ..addAll(notes);
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر تحميل علامات القراءة المحفوظة')),
        );
      }
    }
  }
}
