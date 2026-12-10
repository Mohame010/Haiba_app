part of '../novel_reader_state.dart';

class _SpeechChunk {
  const _SpeechChunk({
    required this.text,
    required this.sourceStart,
    required this.sourceEnd,
  });

  final String text;
  final int sourceStart;
  final int sourceEnd;
}

class _PreparedChapterSpeech {
  const _PreparedChapterSpeech({required this.chunks, required this.segments});

  final List<_SpeechChunk> chunks;
  final List<NovelSpeechAudio> segments;
}

extension _ReaderAudioState on NovelReaderState {
  /// Tries to load pre-generated server audio for the chapter. Returns `true`
  /// if successful and playback state has been fully initialized.
  Future<bool> _tryPreGeneratedAudio(NovelChapter chapter) async {
    if (chapter.text.trim().isEmpty) {
      AppLogger.log(
        'Chapter ${chapter.order} (${chapter.id}) skipped: text is empty.',
        name: 'NOVEL_AUDIO',
      );
      return false;
    }
    final novel = _novel;
    if (novel == null) return false;
    var targetChapter = chapter;
    final voiceId = _readerVoiceId;
    final cacheId =
        'pregen_v4_${novel.id}_${targetChapter.id}_${targetChapter.audioRevision}';
    NovelSpeechAudio? audio = targetChapter.hasPreGeneratedAudio
        ? null
        : await _speech.loadCached(cacheId);
    if (!targetChapter.hasPreGeneratedAudio &&
        audio == null &&
        targetChapter.hasRecordedAudioConfigured) {
      try {
        targetChapter = await _repository.resolveChapterAudio(targetChapter);
        if (mounted && _chapter?.id == targetChapter.id) {
          final updatedChapters = novel.chapters
              .map((item) => item.id == targetChapter.id ? targetChapter : item)
              .toList(growable: false);
          _updateState(() {
            _chapter = targetChapter;
            _novel = Novel(
              id: novel.id,
              title: novel.title,
              description: novel.description,
              level: novel.level,
              coverUrl: novel.coverUrl,
              isFree: novel.isFree,
              chapters: updatedChapters,
              wordDictionary: novel.wordDictionary,
              characters: novel.characters,
              characterRelationships: novel.characterRelationships,
              audioUrl: novel.audioUrl,
              audioTimestampsUrl: novel.audioTimestampsUrl,
              audioRevision: novel.audioRevision,
              videoUrl: novel.videoUrl,
              videoSegments: novel.videoSegments,
              summaryPdfUrl: novel.summaryPdfUrl,
              summaryTitle: novel.summaryTitle,
              novelTextFileUrl: novel.novelTextFileUrl,
              readerPdfPath: novel.readerPdfPath,
              readerPdfPageOffsets: novel.readerPdfPageOffsets,
              hideChapterTab: novel.hideChapterTab,
              resources: novel.resources,
            );
          });
        }
      } catch (_) {
        return false;
      }
    }
    if (!targetChapter.hasPreGeneratedAudio && audio == null) {
      AppLogger.log(
        'Chapter ${chapter.order} (${chapter.id}) has text but no audio/timing pair; skipping audio preparation.',
        name: 'NOVEL_AUDIO',
      );
      return false;
    }
    AppLogger.log(
      'Preparing current chapter ${targetChapter.order}: "${targetChapter.title}".',
      name: 'NOVEL_AUDIO',
    );
    if (targetChapter.hasPreGeneratedAudio) {
      audio = await _speech.downloadPreGeneratedAudio(
        audioUrl: targetChapter.audioUrl!,
        timestampsUrl: targetChapter.audioTimestampsUrl,
        cacheId: cacheId,
        chapterText: targetChapter.text,
        assetRevision: targetChapter.audioRevision,
      );
    }
    if (audio == null ||
        !mounted ||
        _chapter?.id != targetChapter.id ||
        _readerVoiceId != voiceId) {
      if (audio == null) {
        AppLogger.log(
          'Current chapter ${targetChapter.order} preparation returned no audio: ${_speech.lastPreGeneratedAudioError ?? 'no details'}.',
          name: 'NOVEL_AUDIO',
        );
      }
      return false;
    }
    final preparedAudio = audio;
    final preferences = await _preferences.load(widget.novelId);
    final savedMs = preferences?.chapterPositions[targetChapter.id] ?? 0;
    _syncLineOffset = preferences?.chapterSyncOffsets[targetChapter.id] ?? 0;
    _updateState(() {
      _speechAudio = preparedAudio;
      _speechSegments
        ..clear()
        ..add(preparedAudio);
      _speechSegmentOffsets
        ..clear()
        ..add(Duration.zero);
      _speechSegmentSourceOffsets
        ..clear()
        ..add(0);
      final chunk = _SpeechChunk(
        text: targetChapter.text,
        sourceStart: 0,
        sourceEnd: targetChapter.text.length,
      );
      _speechChunks = [chunk];
      _speechSegmentIndex = 0;
      _duration = preparedAudio.duration;
      _position =
          Duration(milliseconds: savedMs).compareTo(preparedAudio.duration) < 0
          ? Duration(milliseconds: savedMs)
          : Duration.zero;
      _positionNotifier.value = _position;
      _rememberPreparedChapter(
        novel: novel,
        chapter: targetChapter,
        voiceId: voiceId,
        chunks: [chunk],
        segments: [preparedAudio],
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _chapter?.id == targetChapter.id) {
        _updatePosition(_position);
      }
    });
    return true;
  }

  List<_SpeechChunk> _buildSpeechChunks(NovelChapter chapter) {
    final sentences = splitNovelSentences(chapter.text);
    final chunks = <_SpeechChunk>[];
    var searchFrom = 0;
    // Very small segments make TTS generation slower than playback and force
    // just_audio to reopen a file at every sentence. Group sentences into
    // larger chunks so the native model has enough runway to prepare the next
    // segment without audible gaps, while keeping the first audio quick and
    // timestamps exact. Larger chunks mean fewer segment transitions and more
    // time for the prefetch loop to stay ahead of playback.
    // Use the same local synthesis and cache path for TXT chapters and text
    // extracted from PDF editions. Longer cached segments reduce player file
    // switches, which are the main source of audible cuts during narration.
    const firstChunkMaxSentences = 5;
    const firstChunkMaxCharacters = 640;
    const maxSentences = 7;
    const maxCharacters = 880;
    for (var index = 0; index < sentences.length;) {
      final first = chapter.text.indexOf(sentences[index], searchFrom);
      if (first < 0) {
        index++;
        continue;
      }
      final isFirstChunk = chunks.isEmpty;
      final limitSentences = isFirstChunk
          ? firstChunkMaxSentences
          : maxSentences;
      final limitCharacters = isFirstChunk
          ? firstChunkMaxCharacters
          : maxCharacters;
      var last = first + sentences[index].length;
      var count = 1;
      while (index + count < sentences.length && count < limitSentences) {
        final next = chapter.text.indexOf(sentences[index + count], last);
        if (next < 0 ||
            next + sentences[index + count].length - first > limitCharacters) {
          break;
        }
        last = next + sentences[index + count].length;
        count++;
      }
      chunks.add(
        _SpeechChunk(
          text: chapter.text.substring(first, last),
          sourceStart: first,
          sourceEnd: last,
        ),
      );
      searchFrom = last;
      index += count;
    }
    return chunks.isEmpty
        ? [
            _SpeechChunk(
              text: chapter.text,
              sourceStart: 0,
              sourceEnd: chapter.text.length,
            ),
          ]
        : chunks;
  }

  Future<NovelSpeechAudio> _loadSpeechSegment(
    Novel novel,
    _SpeechChunk chunk,
    String voiceId, {
    void Function(double progress)? onModelDownloadProgress,
  }) async {
    final fileId = _speechSegmentCacheId(novel, chunk, voiceId);
    final cached = await _speech.loadCached(fileId);
    if (cached != null) return cached;
    return _speech.synthesize(
      chunk.text,
      fileId: fileId,
      voiceId: voiceId,
      onModelDownloadProgress: onModelDownloadProgress,
    );
  }

  /// Prepares local `tiny-voca-english` TTS for [chapter]: restores from cache
  /// if available, otherwise synthesizes the first chunk immediately so
  /// playback can start right away while remaining chunks are cached in the
  /// background.
  Future<bool> _prepareLocalTtsChapter(
    NovelChapter chapter, {
    bool fromBeginning = false,
  }) async {
    final novel = _novel;
    if (novel == null || chapter.text.trim().isEmpty) return false;
    final voiceId = _readerVoiceId;

    if (await _restorePreparedChapter(chapter)) {
      if (fromBeginning && mounted) {
        _updateState(() {
          _speechSegmentIndex = 0;
          _position = Duration.zero;
          _positionNotifier.value = Duration.zero;
        });
      }
      return true;
    }

    final chunks = _buildSpeechChunks(chapter);
    if (chunks.isEmpty) return false;

    final firstChunkCached = await _isSpeechSegmentCached(
      novel,
      chunks.first,
      voiceId,
    );
    if (!firstChunkCached) {
      // Use the same shared preload as Home. This keeps the reader's status
      // accurate if the model was not fully downloaded before navigation.
      await MediaPipeNovelAudioService.preloadVoiceModel();
    }

    final firstAudio = await _loadSpeechSegment(
      novel,
      chunks.first,
      voiceId,
      onModelDownloadProgress: (progress) {
        if (mounted) {
          _updateState(() => _downloadProgress = progress);
        }
      },
    );

    if (!mounted || _chapter?.id != chapter.id || _readerVoiceId != voiceId) {
      return false;
    }

    final preferences = await _preferences.load(widget.novelId);
    if (!mounted || _chapter?.id != chapter.id || _readerVoiceId != voiceId) {
      return false;
    }
    _syncLineOffset = preferences?.chapterSyncOffsets[chapter.id] ?? 0;

    _updateState(() {
      _downloadProgress = null;
      _speechAudio = null;
      _speechSegments.clear();
      _speechSegmentOffsets.clear();
      _speechSegmentSourceOffsets.clear();
      _speechChunks = chunks;
      _appendSpeechSegment(firstAudio, chunks.first);
      _speechSegmentIndex = 0;
      _position = Duration.zero;
      _positionNotifier.value = Duration.zero;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _chapter?.id == chapter.id) {
        _updatePosition(_position);
      }
    });

    if (chunks.length > 1) {
      unawaited(_prefetchSpeechSegments());
    } else {
      _rememberPreparedChapter(
        novel: novel,
        chapter: chapter,
        voiceId: voiceId,
        chunks: chunks,
        segments: _speechSegments,
      );
    }
    return true;
  }

  void _appendSpeechSegment(NovelSpeechAudio audio, _SpeechChunk chunk) {
    final offset = _speechSegments.isEmpty
        ? Duration.zero
        : _speechSegmentOffsets.last + _speechSegments.last.duration;
    _speechSegments.add(audio);
    _speechSegmentOffsets.add(offset);
    _speechSegmentSourceOffsets.add(chunk.sourceStart);
    final timestamps = _speechAudio?.wordTimestamps ?? <WordTimestamp>[];
    timestamps.addAll([
      for (final timestamp in audio.wordTimestamps)
        WordTimestamp(
          word: timestamp.word,
          start: chunk.sourceStart + timestamp.start,
          end: chunk.sourceStart + timestamp.end,
          startSeconds:
              offset.inMicroseconds / Duration.microsecondsPerSecond +
              timestamp.startSeconds,
          endSeconds:
              offset.inMicroseconds / Duration.microsecondsPerSecond +
              timestamp.endSeconds,
        ),
    ]);
    _speechAudio = NovelSpeechAudio(
      path: audio.path,
      duration: offset + audio.duration,
      wordTimestamps: timestamps,
    );
    _duration = _speechAudio!.duration;
  }

  Future<void> _prefetchSpeechSegments() {
    final pending = _speechPrefetchFuture;
    if (pending != null) return pending;
    late Future<void> future;
    future = _prefetchSpeechSegmentsImpl()
        .catchError((Object error, StackTrace stackTrace) {
          if (!_speechPrefetchSuspended && mounted) {
            AppLogger.log(
              'Unable to prepare the next novel audio segment.',
              name: 'NOVEL_AUDIO',
              error: error,
              stackTrace: stackTrace,
            );
          }
        })
        .whenComplete(() {
          if (identical(_speechPrefetchFuture, future)) {
            _speechPrefetchFuture = null;
            // The prefetch window is relative to the playing segment. Starting
            // another pass here before playback advances would hit the same
            // targetEnd and spin indefinitely on completed futures.
            if (mounted && _speechSegments.length == _speechChunks.length) {
              final novel = _novel;
              final chapter = _chapter;
              if (novel != null && chapter != null) {
                _rememberPreparedChapter(
                  novel: novel,
                  chapter: chapter,
                  voiceId: _readerVoiceId,
                  chunks: _speechChunks,
                  segments: _speechSegments,
                );
              }
            }
          }
        });
    _speechPrefetchFuture = future;
    return future;
  }

  void _startRemainingChaptersPrefetch() {
    // Only server recordings are cheap to prefetch. Local synthesis can keep
    // the ONNX runtime busy long after the reader has been closed.
    if (_speechPrefetchSuspended || _chaptersPrefetchFuture != null) return;
    final novel = _novel;
    final currentChapter = _chapter;
    if (novel == null || currentChapter == null || novel.chapters.length < 2) {
      return;
    }

    final voiceId = _readerVoiceId;
    final epoch = ++_chaptersPrefetchEpoch;
    final currentIndex = novel.chapters.indexWhere(
      (chapter) => chapter.id == currentChapter.id,
    );
    final remaining = <NovelChapter>[
      if (currentIndex >= 0 && currentIndex + 1 < novel.chapters.length)
        novel.chapters[currentIndex + 1],
      if (currentIndex > 0) novel.chapters[currentIndex - 1],
    ];
    final eligible = remaining
        .where(
          (chapter) =>
              chapter.text.trim().isNotEmpty &&
              chapter.hasRecordedAudioConfigured,
        )
        .length;
    AppLogger.log(
      'Background preparation queue: $eligible adjacent chapters out of ${remaining.length}; '
      'chapters without text or an audio/timing pair will be skipped.',
      name: 'NOVEL_AUDIO',
    );

    late Future<void> future;
    future =
        _prefetchRemainingChapters(
          novel: novel,
          chapters: remaining,
          voiceId: voiceId,
          epoch: epoch,
        ).whenComplete(() {
          if (identical(_chaptersPrefetchFuture, future)) {
            _chaptersPrefetchFuture = null;
          }
          if (mounted) _updateState(() {});
        });
    _chaptersPrefetchFuture = future;
  }

  Future<void> _prefetchRemainingChapters({
    required Novel novel,
    required List<NovelChapter> chapters,
    required String voiceId,
    required int epoch,
  }) async {
    for (final chapter in chapters) {
      if (!mounted ||
          _speechPrefetchSuspended ||
          epoch != _chaptersPrefetchEpoch ||
          _novel?.id != novel.id ||
          _readerVoiceId != voiceId) {
        return;
      }

      if (chapter.text.trim().isEmpty) {
        AppLogger.log(
          'Background preparation skipped chapter ${chapter.order} (${chapter.id}): text is empty.',
          name: 'NOVEL_AUDIO',
        );
        continue;
      }
      if (!chapter.hasRecordedAudioConfigured) continue;

      // If chapter has pre-generated server audio, download and cache it directly.
      if (chapter.hasRecordedAudioConfigured) {
        final cacheId =
            'pregen_v4_${novel.id}_${chapter.id}_${chapter.audioRevision}';
        try {
          AppLogger.log(
            'Background preparation started for chapter ${chapter.order}: "${chapter.title}" (${chapter.id}).',
            name: 'NOVEL_AUDIO',
          );
          final resolvedChapter = await _repository.resolveChapterAudio(
            chapter,
          );
          if (!resolvedChapter.hasPreGeneratedAudio) {
            AppLogger.log(
              'Could not prepare chapter ${chapter.order}: audio URL pair is unavailable.',
              name: 'NOVEL_AUDIO',
            );
            continue;
          }
          final audio = await _speech.downloadPreGeneratedAudio(
            audioUrl: resolvedChapter.audioUrl!,
            timestampsUrl: resolvedChapter.audioTimestampsUrl,
            cacheId: cacheId,
            chapterText: resolvedChapter.text,
            assetRevision: resolvedChapter.audioRevision,
          );
          if (audio != null &&
              mounted &&
              epoch == _chaptersPrefetchEpoch &&
              _readerVoiceId == voiceId) {
            _rememberPreparedChapter(
              novel: novel,
              chapter: resolvedChapter,
              voiceId: voiceId,
              chunks: [
                _SpeechChunk(
                  text: chapter.text,
                  sourceStart: 0,
                  sourceEnd: chapter.text.length,
                ),
              ],
              segments: [audio],
            );
            AppLogger.log(
              'Background preparation complete for chapter ${chapter.order}: "${chapter.title}" (${chapter.id}).',
              name: 'NOVEL_AUDIO',
            );
          } else {
            AppLogger.log(
              'Background preparation produced no usable audio for chapter ${chapter.order} (${chapter.id}): ${_speech.lastPreGeneratedAudioError ?? 'download or validation failed'}.',
              name: 'NOVEL_AUDIO',
            );
          }
        } catch (error, stackTrace) {
          AppLogger.log(
            'Background preparation threw for chapter ${chapter.order} (${chapter.id}).',
            name: 'NOVEL_AUDIO',
            error: error,
            stackTrace: stackTrace,
          );
        }
        continue;
      }

      // Chapters without server-provided audio are intentionally skipped.
      // On-device TTS/model generation was removed from the app.
    }
  }

  String _preparedChapterKey(
    Novel novel,
    NovelChapter chapter,
    String voiceId,
  ) =>
      '${_chapterAudioCacheId(novel, chapter, voiceId)}_'
      '${chapter.audioRevision}::$voiceId';

  void _rememberPreparedChapter({
    required Novel novel,
    required NovelChapter chapter,
    required String voiceId,
    required List<_SpeechChunk> chunks,
    required List<NovelSpeechAudio> segments,
  }) {
    if (chunks.isEmpty || chunks.length != segments.length) return;
    // The audio and timings already live on disk. Keep only the most recent
    // chapter in memory so visiting a long book does not retain every segment.
    _preparedChapters.clear();
    _preparedChapters[_preparedChapterKey(
      novel,
      chapter,
      voiceId,
    )] = _PreparedChapterSpeech(
      chunks: List<_SpeechChunk>.unmodifiable(chunks),
      segments: List<NovelSpeechAudio>.unmodifiable(segments),
    );
  }

  Future<bool> _isSpeechSegmentCached(
    Novel novel,
    _SpeechChunk chunk,
    String voiceId,
  ) async {
    final fileId = _speechSegmentCacheId(novel, chunk, voiceId);
    return (await _speech.loadCached(fileId)) != null;
  }

  String _speechSegmentCacheId(
    Novel novel,
    _SpeechChunk chunk,
    String voiceId,
  ) {
    final chunkHash = sha256.convert(utf8.encode(chunk.text)).toString();
    // Address local speech by its actual input. Identical passages in the TXT,
    // PDF, and level editions can reuse the same generated audio and timings.
    return 'v7_${novel.id}_tiny_voca_${voiceId}_segment_$chunkHash';
  }

  Future<bool> _restorePreparedChapter(NovelChapter chapter) async {
    final novel = _novel;
    if (novel == null) return false;
    final voiceId = _readerVoiceId;
    final prepared =
        _preparedChapters[_preparedChapterKey(novel, chapter, voiceId)];
    if (prepared != null && prepared.segments.isNotEmpty) {
      final preferences = await _preferences.load(widget.novelId);
      if (!mounted || _chapter?.id != chapter.id || _readerVoiceId != voiceId) {
        return false;
      }
      final savedPosition = Duration(
        milliseconds: preferences?.chapterPositions[chapter.id] ?? 0,
      );
      _syncLineOffset = preferences?.chapterSyncOffsets[chapter.id] ?? 0;
      _updateState(() {
        _speechAudio = null;
        _speechSegments.clear();
        _speechSegmentOffsets.clear();
        _speechSegmentSourceOffsets.clear();
        _speechChunks = prepared.chunks;
        for (var index = 0; index < prepared.segments.length; index++) {
          _appendSpeechSegment(
            prepared.segments[index],
            prepared.chunks[index],
          );
        }
        _speechSegmentIndex = 0;
        _position = savedPosition < _duration ? savedPosition : Duration.zero;
        for (var index = 0; index < _speechSegments.length; index++) {
          final segmentEnd =
              _speechSegmentOffsets[index] + _speechSegments[index].duration;
          if (_position < segmentEnd) {
            _speechSegmentIndex = index;
            break;
          }
        }
        _positionNotifier.value = _position;
      });
      unawaited(_prefetchSpeechSegments());
      return true;
    }

    // Check if segments of this chapter were already prepared on disk by background prefetch
    final chunks = _buildSpeechChunks(chapter);
    if (chunks.isEmpty) return false;
    final cachedSegments = <NovelSpeechAudio>[];
    for (var i = 0; i < chunks.length; i++) {
      final isCached = await _isSpeechSegmentCached(
        novel,
        chunks[i],
        voiceId,
      );
      if (!isCached) break;
      final segment = await _loadSpeechSegment(
        novel,
        chunks[i],
        voiceId,
      );
      cachedSegments.add(segment);
    }

    final minRequired = math.min(2, chunks.length);
    if (cachedSegments.length >= minRequired) {
      if (!mounted || _chapter?.id != chapter.id || _readerVoiceId != voiceId) {
        return false;
      }
      final preferences = await _preferences.load(widget.novelId);
      final savedMs = preferences?.chapterPositions[chapter.id] ?? 0;
      _syncLineOffset = preferences?.chapterSyncOffsets[chapter.id] ?? 0;
      _updateState(() {
        _speechAudio = null;
        _speechSegments.clear();
        _speechSegmentOffsets.clear();
        _speechSegmentSourceOffsets.clear();
        _speechChunks = chunks;
        for (var index = 0; index < cachedSegments.length; index++) {
          _appendSpeechSegment(cachedSegments[index], chunks[index]);
        }
        _speechSegmentIndex = 0;
        _position = savedMs > 0 && savedMs < _duration.inMilliseconds
            ? Duration(milliseconds: savedMs)
            : Duration.zero;
        _positionNotifier.value = _position;
      });
      unawaited(_prefetchSpeechSegments());
      return true;
    }

    return false;
  }

  Future<void> _prefetchSpeechSegmentsImpl() async {
    if (_speechPrefetchSuspended) return;
    final novel = _novel;
    final chapter = _chapter;
    if (novel == null || chapter == null) return;
    final voiceId = _readerVoiceId;
    // Prepare a batch of upcoming segments so playback never catches up with
    // the prefetch cursor. Keeping 3 segments buffered ahead reduces stuttering
    // during playback without hurting startup or memory performance.
    const prefetchAhead = 3;
    final targetEnd = math.min(
      _speechSegmentIndex + prefetchAhead + 1,
      _speechChunks.length,
    );
    while (_speechSegments.length < targetEnd) {
      if (!mounted || _speechPrefetchSuspended) return;
      final index = _speechSegments.length;
      final audio = await _loadSpeechSegment(
        novel,
        _speechChunks[index],
        voiceId,
      );
      if (!mounted ||
          _speechPrefetchSuspended ||
          _chapter?.id != chapter.id ||
          _readerVoiceId != voiceId) {
        return;
      }
      _appendSpeechSegment(audio, _speechChunks[index]);
    }
    _updateState(() {});
  }

  Future<void> _handleNarrationComplete() async {
    if (_switchingChapter ||
        _speechSegmentTransitioning ||
        _speechPrefetchSuspended)
      return;
    if (_speechSegmentIndex + 1 < _speechChunks.length) {
      if (_speechSegments.length <= _speechSegmentIndex + 1) {
        _updateState(() => _speechSegmentTransitioning = true);
        _restoreActiveNarrationWordAfterLayout();
      } else {
        _speechSegmentTransitioning = true;
      }
      try {
        while (_speechSegments.length <= _speechSegmentIndex + 1) {
          final preparedCount = _speechSegments.length;
          await _prefetchSpeechSegments();
          if (!mounted ||
              _speechPrefetchSuspended ||
              _speechSegments.length == preparedCount)
            return;
        }
        _speechSegmentIndex++;
        await _playCurrentSpeechSegment();
        // Keep one segment ahead of playback without delaying the transition.
        unawaited(_prefetchSpeechSegments());
      } finally {
        _speechSegmentTransitioning = false;
        if (mounted) {
          _updateState(() {});
          _restoreActiveNarrationWordAfterLayout();
        }
      }
      return;
    }
    _stopListeningTimer();
    unawaited(_syncBackgroundPlayback());
    final novel = _novel;
    final chapter = _chapter;
    final chapterIndex = novel?.chapters.indexWhere(
      (item) => item.id == chapter?.id,
    );
    final isLastChapter =
        novel != null &&
        chapterIndex != null &&
        chapterIndex >= 0 &&
        chapterIndex == novel.chapters.length - 1;
    if (!isLastChapter) _startNextChapterCountdown();
    if (mounted) {
      _updateState(() {
        _novelCompleted = isLastChapter;
        _activeWordStart = null;
        _activeWordEnd = null;
      });
    }
  }

  Future<void> _playCurrentSpeechSegment({Duration? position}) async {
    if (_speechSegments.isEmpty) return;
    final audio = _speechSegments[_speechSegmentIndex];
    await _player.setSpeed(_playbackRate);
    await _player.setFilePath(audio.path);
    if (audio.sourceAudioStart > Duration.zero ||
        audio.sourceAudioEnd != null) {
      await _player.setClip(
        start: audio.sourceAudioStart,
        end: audio.sourceAudioEnd,
      );
    }
    if (position != null) await _player.seek(position);
    await AudioPlaybackCoordinator.claim(_audioOwner);
    await _player.play();
  }

  Future<void> _restoreChapterAudio(NovelChapter chapter) async {
    final novel = _novel;
    if (novel == null) return;
    final voiceId = _readerVoiceId;
    final audio = await _speech.loadCached(
      _chapterAudioCacheId(novel, chapter, voiceId),
    );
    if (!mounted ||
        _chapter?.id != chapter.id ||
        _readerVoiceId != voiceId ||
        audio == null) {
      return;
    }
    final preferences = await _preferences.load(widget.novelId);
    final savedMs = preferences?.chapterPositions[chapter.id] ?? 0;
    _syncLineOffset = preferences?.chapterSyncOffsets[chapter.id] ?? 0;
    _updateState(() {
      _speechAudio = audio;
      _speechSegments
        ..clear()
        ..add(audio);
      _speechSegmentOffsets
        ..clear()
        ..add(Duration.zero);
      _speechSegmentSourceOffsets
        ..clear()
        ..add(0);
      _speechChunks = [
        _SpeechChunk(
          text: chapter.text,
          sourceStart: 0,
          sourceEnd: chapter.text.length,
        ),
      ];
      _speechSegmentIndex = 0;
      _duration = audio.duration;
      _position = Duration(milliseconds: savedMs).compareTo(audio.duration) < 0
          ? Duration(milliseconds: savedMs)
          : Duration.zero;
      _positionNotifier.value = _position;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _chapter?.id == chapter.id) _updatePosition(_position);
    });
  }

  String _chapterAudioCacheId(
    Novel novel,
    NovelChapter chapter,
    String voiceId,
  ) =>
      'v7_${novel.id}_tiny_voca_'
      '${sha256.convert(utf8.encode(chapter.text)).toString().substring(0, 12)}'
      '${voiceId == _femaleVoiceId ? '' : '_$voiceId'}';

  String _wordAudioCacheId(String novelId, String normalizedWord) =>
      'word_cache_${novelId}_$normalizedWord'
      '${_readerVoiceId == _femaleVoiceId ? '' : '_$_readerVoiceId'}';

  Future<void> _setReaderVoice(String voiceId) async {
    if (_modelLoading ||
        _wordLoading ||
        (voiceId != _femaleVoiceId && voiceId != _maleVoiceId) ||
        voiceId == _readerVoiceId) {
      return;
    }

    final wasPlaying = _player.playing;
    _chaptersPrefetchEpoch++;
    await _wordPlayer.stop();
    if (wasPlaying) await _player.stop();
    if (!mounted) return;
    _updateState(() {
      _readerVoiceId = voiceId;
      _speechAudio = null;
      _speechSegments.clear();
      _speechSegmentOffsets.clear();
      _speechSegmentSourceOffsets.clear();
      _speechChunks = const [];
      _duration = Duration.zero;
    });
    await _saveReadingPreferences();
    if (wasPlaying && mounted) await _toggleAudio();
  }

  void _resyncHighlight() {
    _syncLineOffset = _syncLineOffset == 0 ? 1 : 0;
    _schedulePreferencesSave();
    if (_speechSegments.isNotEmpty) {
      final localPosition =
          _position - _speechSegmentOffsets[_speechSegmentIndex];
      _updatePosition(localPosition.isNegative ? Duration.zero : localPosition);
    }
    if (mounted) _updateState(() {});
  }

  WordTimestamp? _timestampForWord(int? start, int? end) {
    if (start == null || end == null || end <= start) return null;
    for (final timestamp
        in _speechAudio?.wordTimestamps ?? const <WordTimestamp>[]) {
      if (timestamp.start < end &&
          timestamp.end > start &&
          timestamp.startSeconds.isFinite &&
          timestamp.endSeconds.isFinite &&
          timestamp.startSeconds >= 0 &&
          timestamp.endSeconds > timestamp.startSeconds) {
        return timestamp;
      }
    }
    return null;
  }

  Future<void> _disposeAudioResources() async {
    await _player.dispose();
    await _wordPlayer.dispose();
    for (final player in _ambiencePlayers.values) {
      await player.dispose();
    }
    await _speech.dispose();
    _mixerPosition.dispose();
    _positionNotifier.dispose();
    _readerScrollController.dispose();
  }
}
