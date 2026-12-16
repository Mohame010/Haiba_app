import 'dart:async';
import 'dart:convert';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import '../../../core/theme/app_colors.dart';
import '../../../novels/domain/novel_entities.dart';
import '../../../novels/domain/novel_text_alignment.dart';
import '../../../novels/domain/novel_word_normalizer.dart';
import '../../data/services/podcast_cache_service.dart';
import '../../data/services/podcast_translation_service.dart';
import '../../domain/entities/podcast_entity.dart';
import '../../../core/services/gemini_batch_translation_service.dart';
import '../../../core/services/shared_translation_cache_service.dart';

typedef OnWordTapCallback =
    void Function(
      String word,
      NovelWord? dictionaryWord,
      GlobalKey wordKey,
      String sentenceContext,
    );

class _ParsedTimedWord {
  const _ParsedTimedWord({
    required this.word,
    required this.start,
    required this.end,
    this.speaker = '',
  });

  final String word;
  final double start;
  final double end;
  final String speaker;
}

class _TranscriptSegment {
  _TranscriptSegment({
    required this.englishText,
    required this.arabicText,
    this.speaker = '',
    this.startSeconds,
    this.endSeconds,
    this.wordTimings = const [],
    this.geminiVerified = false,
  });

  final String englishText;
  String arabicText;
  final String speaker;
  final double? startSeconds;
  final double? endSeconds;
  final List<({double start, double end})> wordTimings;
  bool geminiVerified;

  bool get hasTiming =>
      startSeconds != null && endSeconds != null && wordTimings.isNotEmpty;
}

class PodcastTeleprompterText extends StatefulWidget {
  const PodcastTeleprompterText({
    super.key,
    required this.episode,
    required this.currentSeconds,
    required this.totalDurationSeconds,
    this.isPlaying = true,
    required this.englishFontSize,
    required this.arabicFontSize,
    required this.textColor,
    required this.highlightColor,
    required this.pageColor,
    required this.showTranslation,
    this.preferGeminiTranslation = false,
    required this.onWordTap,
    required this.onTranslatePhrase,
    this.onLineTap,
  });

  final PodcastEpisode episode;
  final double currentSeconds;
  final int totalDurationSeconds;
  final bool isPlaying;
  final double englishFontSize;
  final double arabicFontSize;
  final Color textColor;
  final Color highlightColor;
  final Color pageColor;
  final bool showTranslation;
  final bool preferGeminiTranslation;
  final OnWordTapCallback onWordTap;
  final void Function(String phrase, String sentenceContext) onTranslatePhrase;
  final ValueChanged<double>? onLineTap;

  @override
  State<PodcastTeleprompterText> createState() =>
      _PodcastTeleprompterTextState();
}

class _PodcastTeleprompterTextState extends State<PodcastTeleprompterText> {
  static const List<Color> _speakerPaletteLight = [
    Color(0xFF4F46E5), // Deep Indigo
    Color(0xFF047857), // Deep Emerald
    Color(0xFFB45309), // Deep Amber
    Color(0xFFBE123C), // Deep Rose
    Color(0xFF7E22CE), // Deep Violet
    Color(0xFF0369A1), // Deep Sky
  ];

  static const List<Color> _speakerPaletteDark = [
    Color(0xFFA5B4FC), // Soft Indigo
    Color(0xFF6EE7B7), // Soft Emerald
    Color(0xFFFCD34D), // Soft Amber
    Color(0xFFFDA4AF), // Soft Rose
    Color(0xFFD8B4FE), // Soft Violet
    Color(0xFF7DD3FC), // Soft Sky
  ];

  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};
  final Map<String, TapGestureRecognizer> _wordTapRecognizers = {};

  List<_TranscriptSegment> _segments = [];
  List<int> _timedSegmentIndexes = const [];
  String _transcriptText = '';
  String _transcriptTranslation = '';
  List<String> _speakers = [];
  int _lastActiveIndex = -1;
  bool _isAutoScrolling = false;
  bool _userInteractingWithScroll = false;
  bool _userScrolledAway = false;
  Timer? _autoResumeScrollTimer;
  bool _translationWorkerRunning = false;
  String _translationEpisodeId = '';
  final Set<int> _failedGeminiIndexes = {};
  bool _sharedPublishStarted = false;
  bool _sharedLookupComplete = false;
  String _selectedPhraseText = '';
  String _selectedPhraseContext = '';

  @override
  void initState() {
    super.initState();
    _initEpisodeContent();
  }

  @override
  void didUpdateWidget(covariant PodcastTeleprompterText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.episode.id != widget.episode.id) {
      _lineKeys.clear();
      for (final recognizer in _wordTapRecognizers.values) {
        recognizer.dispose();
      }
      _wordTapRecognizers.clear();
      _userScrolledAway = false;
      _userInteractingWithScroll = false;
      _autoResumeScrollTimer?.cancel();
      _translationWorkerRunning = false;
      _failedGeminiIndexes.clear();
      _sharedPublishStarted = false;
      _sharedLookupComplete = false;
      _initEpisodeContent();
      _autoScrollToActive(force: true);
    } else if (oldWidget.episode.audioTimestampsUrl !=
            widget.episode.audioTimestampsUrl ||
        oldWidget.episode.audioTimestampsData !=
            widget.episode.audioTimestampsData) {
      _sharedLookupComplete = false;
      unawaited(_reloadTimestampsAndTranslations());
    }

    if (!oldWidget.showTranslation && widget.showTranslation) {
      _kickOffTranslations();
    }

    if (!oldWidget.isPlaying && widget.isPlaying) {
      _userInteractingWithScroll = false;
      _autoResumeScrollTimer?.cancel();
      _autoScrollToActive(force: true);
    } else if ((oldWidget.currentSeconds - widget.currentSeconds).abs() > 1.2) {
      _userInteractingWithScroll = false;
      _autoResumeScrollTimer?.cancel();
      _autoScrollToActive(force: true);
    } else {
      _autoScrollToActive();
    }
  }

  Future<void> _initEpisodeContent() async {
    _translationEpisodeId = widget.episode.id;
    _transcriptText = widget.episode.text;
    _transcriptTranslation = widget.episode.translation;
    _alignLegacyText();
    if (_transcriptText.trim().isEmpty &&
        widget.episode.textFileUrl?.trim().isNotEmpty == true) {
      await _loadTranscriptFile();
    }
    await _applyCachedTranslations();
    await _loadTimestamps();
    await _loadSharedTranslation();
    if (!mounted || widget.episode.id != _translationEpisodeId) return;
    _sharedLookupComplete = true;
    _publishSharedTranslation();
    if (widget.showTranslation) {
      _kickOffTranslations();
    }
  }

  String get _sharedKind =>
      widget.episode.id.startsWith('edu_video_') ? 'video' : 'podcast';

  List<int> get _translatableIndices => [
    for (var i = 0; i < _segments.length; i++)
      if (_segments[i].englishText.trim().isNotEmpty) i,
  ];

  Future<void> _loadSharedTranslation() async {
    final episodeId = widget.episode.id;
    final indices = _translatableIndices;
    final sources = [for (final i in indices) _segments[i].englishText];
    final saved = await SharedTranslationCacheService.instance.load(
      kind: _sharedKind,
      id: episodeId,
      sources: sources,
    );
    if (saved == null || !mounted || widget.episode.id != episodeId) return;
    setState(() {
      for (var i = 0; i < indices.length; i++) {
        final segment = _segments[indices[i]];
        segment.arabicText = saved[i];
        segment.geminiVerified = true;
      }
    });
  }

  void _publishSharedTranslation() {
    if (_sharedPublishStarted) return;
    final indices = _translatableIndices;
    if (indices.isEmpty ||
        indices.any((i) =>
            !_segments[i].geminiVerified ||
            _segments[i].arabicText.trim().isEmpty)) {
      return;
    }
    _sharedPublishStarted = true;
    unawaited(SharedTranslationCacheService.instance.publish(
      kind: _sharedKind,
      id: widget.episode.id,
      sources: [for (final i in indices) _segments[i].englishText],
      translations: [for (final i in indices) _segments[i].arabicText],
    ));
  }

  Future<void> _loadTranscriptFile() async {
    final url = widget.episode.textFileUrl?.trim();
    if (url == null || url.isEmpty || !url.startsWith('http')) return;
    try {
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) return;
      final rawText = utf8.decode(response.bodyBytes, allowMalformed: true);
      var transcript = rawText.trim();
      var translation = '';
      try {
        final decoded = jsonDecode(transcript);
        if (decoded is Map) {
          transcript =
              (decoded['text'] ??
                      decoded['transcript'] ??
                      decoded['content'] ??
                      decoded['body'] ??
                      '')
                  .toString();
          translation = (decoded['translation'] ?? '').toString();
          final paragraphs = decoded['paragraphs'];
          if (transcript.trim().isEmpty && paragraphs is List) {
            final english = <String>[];
            final arabic = <String>[];
            for (final item in paragraphs) {
              if (item is String) {
                english.add(item.trim());
              } else if (item is Map) {
                final paragraph =
                    (item['text'] ?? item['english'] ?? item['paragraph'] ?? '')
                        .toString()
                        .trim();
                if (paragraph.isNotEmpty) english.add(paragraph);
                final translated = (item['translation'] ?? item['arabic'] ?? '')
                    .toString()
                    .trim();
                if (translated.isNotEmpty) arabic.add(translated);
              }
            }
            transcript = english.join('\n\n');
            if (translation.isEmpty) translation = arabic.join('\n\n');
          }
          if (transcript.trim().isEmpty) {
            final chapters = decoded['chapters'];
            final chapterItems = chapters is List
                ? chapters
                : chapters is Map
                ? chapters.entries
                      .map((entry) => {'title': entry.key, 'text': entry.value})
                      .toList()
                : const [];
            final sections = <String>[];
            for (final chapter in chapterItems) {
              if (chapter is String) {
                sections.add(chapter.trim());
              } else if (chapter is Map) {
                final body =
                    chapter['text'] ??
                    chapter['transcript'] ??
                    chapter['content'] ??
                    chapter['body'] ??
                    chapter['paragraphs'];
                if (body is List) {
                  sections.add(
                    body
                        .map(
                          (item) => item is Map
                              ? (item['text'] ?? item['english'] ?? '')
                                    .toString()
                              : item.toString(),
                        )
                        .where((item) => item.trim().isNotEmpty)
                        .join('\n\n'),
                  );
                } else if (body != null) {
                  sections.add(body.toString().trim());
                }
              }
            }
            transcript = sections
                .where((section) => section.isNotEmpty)
                .join('\n\n');
          }
        }
      } catch (_) {
        // Plain .txt files are displayed as paragraph-separated text.
      }
      if (!mounted ||
          _translationEpisodeId != widget.episode.id ||
          transcript.trim().isEmpty)
        return;
      _transcriptText = transcript;
      _transcriptTranslation = translation;
      _alignLegacyText();
      setState(() {});
    } catch (error) {
      debugPrint(
        '[PodcastTeleprompterText] Could not load transcript file: $error',
      );
    }
  }

  void _alignLegacyText() {
    final aligned = alignNovelText(_transcriptText, _transcriptTranslation);
    _replaceSegments(aligned
        .map(
          (pair) =>
              _TranscriptSegment(englishText: pair.$1, arabicText: pair.$2),
        )
        .toList());
    _speakers = [];
  }

  void _replaceSegments(List<_TranscriptSegment> segments) {
    _segments = segments;
    _timedSegmentIndexes = [
      for (var i = 0; i < segments.length; i++)
        if (segments[i].hasTiming) i,
    ];
  }

  Future<bool> _applyCachedTranslationsTo(
    List<_TranscriptSegment> segments,
  ) async {
    if (segments.isEmpty) return false;
    final cache = await PodcastTranslationService.instance.loadEpisodeCache(
      widget.episode.id,
    );
    bool changed = false;
    for (final seg in segments) {
      if (seg.arabicText.trim().isNotEmpty &&
          !widget.preferGeminiTranslation) {
        continue;
      }
      final key = PodcastTranslationService.instance.keyForParagraph(
        seg.englishText,
      );
      final cached = cache[key];
      if (cached != null && cached.isNotEmpty) {
        seg.arabicText = cached;
        seg.geminiVerified = true;
        changed = true;
      }
    }
    return changed;
  }

  Future<void> _applyCachedTranslations() async {
    final changed = await _applyCachedTranslationsTo(_segments);
    if (!mounted || _translationEpisodeId != widget.episode.id) return;
    if (changed && mounted) {
      setState(() {});
    }
  }

  Future<void> _loadTimestamps() async {
    try {
      final cachedOrFetched = await PodcastCacheService.instance
          .getOrFetchTimestamps(widget.episode);
      if (cachedOrFetched != null && mounted) {
        await _parseAndApplyTimestamps(cachedOrFetched);
      }
    } catch (e) {
      debugPrint('[PodcastTeleprompterText] Could not load timestamps: $e');
    }
  }

  Future<void> _reloadTimestampsAndTranslations() async {
    final episodeId = widget.episode.id;
    await _loadTimestamps();
    await _loadSharedTranslation();
    if (!mounted || widget.episode.id != episodeId) return;
    _sharedLookupComplete = true;
    if (mounted && widget.showTranslation) _kickOffTranslations();
  }

  Future<void> _parseAndApplyTimestamps(dynamic raw) async {
    if (raw == null) return;
    try {
      final parsedWords = <_ParsedTimedWord>[];

      List<dynamic>? rawList;
      if (raw is List) {
        rawList = raw;
      } else if (raw is Map) {
        if (raw['timestamps'] is List) {
          rawList = raw['timestamps'] as List;
        } else if (raw['words'] is List) {
          rawList = raw['words'] as List;
        } else if (raw['segments'] is List) {
          for (final seg in raw['segments']) {
            if (seg is Map && seg['words'] is List) {
              rawList ??= [];
              final segSpeaker = seg['speaker']?.toString().trim() ?? '';
              for (final w in (seg['words'] as List)) {
                if (w is Map) {
                  final copy = Map<String, dynamic>.from(w);
                  if ((copy['speaker'] == null ||
                          copy['speaker'].toString().trim().isEmpty) &&
                      segSpeaker.isNotEmpty) {
                    copy['speaker'] = segSpeaker;
                  }
                  rawList.add(copy);
                } else {
                  rawList.add(w);
                }
              }
            }
          }
        }
      }

      if (rawList != null && rawList.isNotEmpty) {
        // Detect if values are in milliseconds (e.g. 200, 428) or seconds (0.2, 0.428)
        bool isMs = false;
        for (final item in rawList) {
          if (item is Map) {
            final s =
                double.tryParse(
                  (item['start'] ??
                          item['startSeconds'] ??
                          item['start_time'] ??
                          0)
                      .toString(),
                ) ??
                0;
            final e =
                double.tryParse(
                  (item['end'] ?? item['endSeconds'] ?? item['end_time'] ?? 0)
                      .toString(),
                ) ??
                0;
            if (s > 200 || e > 200) {
              isMs = true;
              break;
            }
          }
        }

        for (final item in rawList) {
          if (item is Map) {
            final w = (item['word'] ?? item['text'])?.toString().trim() ?? '';
            final rawS =
                double.tryParse(
                  (item['start'] ??
                          item['startSeconds'] ??
                          item['start_time'] ??
                          0)
                      .toString(),
                ) ??
                0.0;
            final rawE =
                double.tryParse(
                  (item['end'] ?? item['endSeconds'] ?? item['end_time'] ?? 0)
                      .toString(),
                ) ??
                0.0;
            final speaker = item['speaker']?.toString().trim() ?? '';

            final s = isMs ? rawS / 1000.0 : rawS;
            final e = isMs ? rawE / 1000.0 : rawE;

            if (w.isNotEmpty) {
              parsedWords.add(
                _ParsedTimedWord(
                  word: w,
                  start: s,
                  end: e >= s ? e : s + 0.25,
                  speaker: speaker,
                ),
              );
            }
          }
        }
      }

      if (parsedWords.isEmpty || !mounted) return;

      final hasSpeakers = parsedWords.any((w) => w.speaker.isNotEmpty);
      final hasLegacyText = _transcriptText.trim().isNotEmpty;

      // Use BBC word-grouped mode if episode has no pre-stored text OR
      // if timestamps carry speaker diarization and no pre-stored translation.
      if (!hasLegacyText ||
          (hasSpeakers && _transcriptTranslation.trim().isEmpty)) {
        final built = _buildSegmentsFromBbcWords(parsedWords);
        await _applyCachedTranslationsTo(built.segments);
        if (mounted && _translationEpisodeId == widget.episode.id) {
          setState(() {
            _replaceSegments(built.segments);
            _speakers = built.speakers;
          });
        }
      } else {
        // Legacy text alignment with word timings
        final timedSegments = _mapWordsToLegacySegments(parsedWords);
        await _applyCachedTranslationsTo(timedSegments);
        if (mounted && _translationEpisodeId == widget.episode.id) {
          setState(() {
            _replaceSegments(timedSegments);
          });
        }
      }
    } catch (e) {
      debugPrint('[PodcastTeleprompterText] Error parsing timestamps JSON: $e');
    }
  }

  ({List<_TranscriptSegment> segments, List<String> speakers})
  _buildSegmentsFromBbcWords(List<_ParsedTimedWord> words) {
    final segments = <_TranscriptSegment>[];
    final speakersOrder = <String>[];
    final currentWords = <_ParsedTimedWord>[];

    void flush() {
      if (currentWords.isEmpty) return;
      final speaker = currentWords.first.speaker;
      if (speaker.isNotEmpty && !speakersOrder.contains(speaker)) {
        speakersOrder.add(speaker);
      }
      segments.add(
        _TranscriptSegment(
          englishText: currentWords.map((w) => w.word).join(' '),
          arabicText: '',
          speaker: speaker,
          startSeconds: currentWords.first.start,
          endSeconds: currentWords.last.end,
          wordTimings: currentWords
              .map((w) => (start: w.start, end: w.end))
              .toList(),
        ),
      );
      currentWords.clear();
    }

    for (int i = 0; i < words.length; i++) {
      final w = words[i];
      if (currentWords.isNotEmpty) {
        final prev = currentWords.last;
        final speakerChanged =
            w.speaker.isNotEmpty &&
            prev.speaker.isNotEmpty &&
            w.speaker != prev.speaker;
        final longPause = (w.start - prev.end) > 1.25;
        final endsSentence = RegExp(r'[.!?]["”\x27]?$').hasMatch(prev.word);
        final reachedIdealLength = currentWords.length >= 12 && endsSentence;
        final tooLong = currentWords.length >= 28 && endsSentence;
        final hardCap = currentWords.length >= 36;

        if (speakerChanged ||
            longPause ||
            reachedIdealLength ||
            tooLong ||
            hardCap) {
          flush();
        }
      }
      currentWords.add(w);
    }
    flush();

    return (segments: segments, speakers: speakersOrder);
  }

  String _cleanWord(String s) =>
      s.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase();

  List<_TranscriptSegment> _mapWordsToLegacySegments(
    List<_ParsedTimedWord> allWords,
  ) {
    if (allWords.isEmpty || _segments.isEmpty) {
      return _segments;
    }

    final textWords =
        <({int lineIdx, int wordIdx, String rawWord, String clean})>[];
    for (int l = 0; l < _segments.length; l++) {
      final lineTokens = _segments[l].englishText
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      for (int w = 0; w < lineTokens.length; w++) {
        textWords.add((
          lineIdx: l,
          wordIdx: w,
          rawWord: lineTokens[w],
          clean: _cleanWord(lineTokens[w]),
        ));
      }
    }

    if (textWords.isEmpty) return _segments;

    final assignedTimings = List<({double start, double end})?>.filled(
      textWords.length,
      null,
    );

    int aCursor = 0;
    for (int t = 0; t < textWords.length; t++) {
      if (aCursor >= allWords.length) break;
      final target = textWords[t].clean;
      if (target.isEmpty) continue;
      final aCand = _cleanWord(allWords[aCursor].word);

      if (aCand == target) {
        assignedTimings[t] = (
          start: allWords[aCursor].start,
          end: allWords[aCursor].end,
        );
        aCursor++;
        continue;
      }

      if (t + 1 < textWords.length) {
        final combinedText = target + textWords[t + 1].clean;
        if (aCand == combinedText) {
          final s = allWords[aCursor].start;
          final e = allWords[aCursor].end;
          final mid = s + (e - s) * 0.5;
          assignedTimings[t] = (start: s, end: mid);
          assignedTimings[t + 1] = (start: mid, end: e);
          aCursor++;
          t++;
          continue;
        }
      }

      if (aCursor + 1 < allWords.length) {
        final combinedAudio = aCand + _cleanWord(allWords[aCursor + 1].word);
        if (target == combinedAudio) {
          assignedTimings[t] = (
            start: allWords[aCursor].start,
            end: allWords[aCursor + 1].end,
          );
          aCursor += 2;
          continue;
        }
      }

      int foundA = -1;
      for (int s = aCursor + 1; s < allWords.length && s <= aCursor + 6; s++) {
        if (_cleanWord(allWords[s].word) == target) {
          foundA = s;
          break;
        }
      }
      if (foundA != -1) {
        aCursor = foundA;
        assignedTimings[t] = (
          start: allWords[aCursor].start,
          end: allWords[aCursor].end,
        );
        aCursor++;
        continue;
      }

      assignedTimings[t] = (
        start: allWords[aCursor].start,
        end: allWords[aCursor].end,
      );
      aCursor++;
    }

    double lastEnd = 0.0;
    for (int t = 0; t < textWords.length; t++) {
      if (assignedTimings[t] == null) {
        double nextStart = lastEnd + 0.8;
        for (int k = t + 1; k < textWords.length; k++) {
          if (assignedTimings[k] != null) {
            nextStart = assignedTimings[k]!.start;
            break;
          }
        }
        final gap = (nextStart - lastEnd) / 2;
        assignedTimings[t] = (
          start: lastEnd,
          end: lastEnd + (gap > 0.2 ? gap : 0.3),
        );
      }
      lastEnd = assignedTimings[t]!.end;
    }

    final result = <_TranscriptSegment>[];
    int tokenIdx = 0;
    for (int l = 0; l < _segments.length; l++) {
      final seg = _segments[l];
      final lineTokens = seg.englishText
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      final currentLineWords = <({double start, double end})>[];
      for (int w = 0; w < lineTokens.length; w++) {
        if (tokenIdx < assignedTimings.length &&
            assignedTimings[tokenIdx] != null) {
          currentLineWords.add(assignedTimings[tokenIdx]!);
        } else {
          currentLineWords.add((start: lastEnd, end: lastEnd + 0.3));
        }
        tokenIdx++;
      }
      result.add(
        _TranscriptSegment(
          englishText: seg.englishText,
          arabicText: seg.arabicText,
          speaker: seg.speaker,
          startSeconds: currentLineWords.isNotEmpty
              ? currentLineWords.first.start
              : null,
          endSeconds: currentLineWords.isNotEmpty
              ? currentLineWords.last.end
              : null,
          wordTimings: currentLineWords,
        ),
      );
    }
    return result;
  }

  /// Translates sequential batches, starting near the active segment.
  void _kickOffTranslations() {
    if (_translationWorkerRunning ||
        !_sharedLookupComplete ||
        !widget.showTranslation) return;
    _runTranslationQueue();
  }

  Future<void> _runTranslationQueue() async {
    _translationWorkerRunning = true;
    final epId = widget.episode.id;
    var cursor = _calculateActiveIndex();
    var wrapped = false;
    try {
      while (mounted &&
          widget.showTranslation &&
          _translationEpisodeId == epId) {
        if (cursor >= _segments.length) {
          if (wrapped) break;
          cursor = 0;
          wrapped = true;
        }
        final indices = <int>[];
        var lineCount = 0;
        for (var i = cursor; i < _segments.length && indices.length < 12; i++) {
          final segment = _segments[i];
          final needsGemini =
              widget.preferGeminiTranslation && !segment.geminiVerified;
          if (segment.englishText.trim().isNotEmpty &&
              (segment.arabicText.trim().isEmpty || needsGemini) &&
              !_failedGeminiIndexes.contains(i)) {
            final lines = segment.englishText.split('\n').length;
            if (indices.isNotEmpty && lineCount + lines > 15) break;
            indices.add(i);
            lineCount += lines;
          }
        }
        if (indices.isEmpty) {
          cursor = _segments.length;
          continue;
        }
        final sources = [for (final i in indices) _segments[i].englishText];
        final contextStart = indices.first > 2 ? indices.first - 2 : 0;
        final contextEnd = indices.last + 3 < _segments.length
            ? indices.last + 3
            : _segments.length;
        final selected = indices.toSet();
        final surroundingContext = [
          for (var i = contextStart; i < contextEnd; i++)
            if (!selected.contains(i))
              _segments[i].englishText,
        ].where((text) => text.trim().isNotEmpty).join('\n');
        final gemini = await GeminiBatchTranslationService.translate(
          context,
          sources,
          surroundingContext: surroundingContext,
        );
        if (!mounted ||
            !widget.showTranslation ||
            _translationEpisodeId != epId) {
          break;
        }
        if (gemini == null && widget.preferGeminiTranslation) break;
        final translations = gemini ??
            (widget.preferGeminiTranslation
                ? List<String>.filled(sources.length, '')
                : await Future.wait([
                    for (final source in sources)
                      PodcastTranslationService.instance.translateTextFree(
                        source,
                      ),
                  ]));
        if (!mounted ||
            !widget.showTranslation ||
            _translationEpisodeId != epId) {
          break;
        }
        for (var j = 0; j < indices.length; j++) {
          final translated = translations[j];
          final segment = _segments[indices[j]];
          segment.arabicText = translated;
          segment.geminiVerified = gemini != null && translated.isNotEmpty;
          if (gemini == null) {
            if (!widget.preferGeminiTranslation) {
              _failedGeminiIndexes.add(indices[j]);
            }
          } else {
            _failedGeminiIndexes.remove(indices[j]);
          }
        }
        if (gemini != null) {
          unawaited(PodcastTranslationService.instance.cacheParagraphs(
            episodeId: epId,
            sources: sources,
            translations: gemini,
          ));
        }

        if (mounted && _translationEpisodeId == epId) {
          setState(() {});
        }
        _publishSharedTranslation();
        cursor = indices.last + 1;
        await WidgetsBinding.instance.endOfFrame;
      }
    } catch (error) {
      debugPrint('[PodcastTeleprompterText] Translation failed: $error');
    } finally {
      _translationWorkerRunning = false;
    }
  }

  Color _colorForSpeaker(String speaker) {
    final isDark =
        ThemeData.estimateBrightnessForColor(widget.pageColor) ==
        Brightness.dark;
    final palette = isDark ? _speakerPaletteDark : _speakerPaletteLight;
    if (speaker.isEmpty) return widget.highlightColor;
    final idx = _speakers.indexOf(speaker);
    if (idx < 0) return palette[0];
    return palette[idx % palette.length];
  }

  String _labelForSpeaker(String speaker) {
    final custom = widget.episode.speakerNames[speaker];
    if (custom != null && custom.isNotEmpty) return custom;
    return 'المتحدث $speaker';
  }

  void _autoScrollToActive({bool force = false}) {
    if (_segments.isEmpty || _isAutoScrolling) return;
    if (_userInteractingWithScroll && !force) return;

    final activeIndex = _calculateActiveIndex();
    if (!force && activeIndex == _lastActiveIndex) return;
    if (widget.showTranslation && activeIndex ~/ 2 != _lastActiveIndex ~/ 2) {
      _kickOffTranslations();
    }
    _lastActiveIndex = activeIndex;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final keyContext = _lineKeys[activeIndex]?.currentContext;
      if (keyContext != null) {
        _isAutoScrolling = true;
        Scrollable.ensureVisible(
          keyContext,
          alignment: 0.5,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOutCubic,
        ).then((_) {
          if (mounted) {
            _isAutoScrolling = false;
            if (_userScrolledAway) {
              setState(() => _userScrolledAway = false);
            }
          }
        });
      } else {
        final totalLines = _segments.length;
        if (totalLines > 0 && _scrollController.position.hasContentDimensions) {
          final maxScroll = _scrollController.position.maxScrollExtent;
          final targetOffset = ((activeIndex / totalLines) * maxScroll).clamp(
            0.0,
            maxScroll,
          );

          _isAutoScrolling = true;
          _scrollController
              .animateTo(
                targetOffset,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
              )
              .then((_) {
                if (!mounted) return;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  final contextAfterScroll =
                      _lineKeys[activeIndex]?.currentContext;
                  if (contextAfterScroll != null) {
                    Scrollable.ensureVisible(
                      contextAfterScroll,
                      alignment: 0.5,
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeInOutCubic,
                    ).then((_) {
                      if (mounted) {
                        _isAutoScrolling = false;
                        if (_userScrolledAway) {
                          setState(() => _userScrolledAway = false);
                        }
                      }
                    });
                  } else {
                    _isAutoScrolling = false;
                  }
                });
              });
        }
      }
    });
  }

  int _calculateActiveIndex() {
    final totalLines = _segments.length;
    if (totalLines == 0) return 0;

    if (_timedSegmentIndexes.isNotEmpty) {
      // Slight 80ms lookahead so visual highlight stays tightly locked with audio
      final cur = widget.currentSeconds + 0.08;
      var low = 0;
      var high = _timedSegmentIndexes.length;
      while (low < high) {
        final mid = (low + high) >> 1;
        final index = _timedSegmentIndexes[mid];
        if (_segments[index].startSeconds! <= cur) {
          low = mid + 1;
        } else {
          high = mid;
        }
      }
      if (low == 0) return _timedSegmentIndexes.first;
      return _timedSegmentIndexes[low - 1];
    }

    final totalDuration = widget.totalDurationSeconds > 0
        ? widget.totalDurationSeconds.toDouble()
        : 1.0;
    final progress = (widget.currentSeconds / totalDuration).clamp(0.0, 1.0);
    return (progress * totalLines).floor().clamp(0, totalLines - 1);
  }

  @override
  void dispose() {
    _autoResumeScrollTimer?.cancel();
    for (final recognizer in _wordTapRecognizers.values) {
      recognizer.dispose();
    }
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_segments.isEmpty) {
      return Center(
        child: Text(
          'لا يوجد نص متاح لهذه الحلقة',
          style: TextStyle(
            color: widget.textColor.withValues(alpha: 0.6),
            fontFamily: 'IBM',
          ),
        ),
      );
    }

    final totalLines = _segments.length;
    final totalDuration = widget.totalDurationSeconds > 0
        ? widget.totalDurationSeconds.toDouble()
        : 1.0;

    final activeIndex = _calculateActiveIndex();
    final viewportHeight = MediaQuery.sizeOf(context).height;

    final listView = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification) {
          if (notification.dragDetails != null) {
            _userInteractingWithScroll = true;
            _autoResumeScrollTimer?.cancel();
            if (!_userScrolledAway && mounted) {
              setState(() => _userScrolledAway = true);
            }
          }
        } else if (notification is ScrollEndNotification) {
          if (_userInteractingWithScroll) {
            _autoResumeScrollTimer?.cancel();
            if (widget.isPlaying) {
              _autoResumeScrollTimer = Timer(
                const Duration(milliseconds: 2500),
                () {
                  if (mounted && widget.isPlaying) {
                    _userInteractingWithScroll = false;
                    _autoScrollToActive(force: true);
                  }
                },
              );
            }
          }
        }
        return false;
      },
      child: ListView.builder(
        controller: _scrollController,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.only(
          left: 18,
          right: 18,
          top: _speakers.length >= 2 ? 72 : viewportHeight * 0.30,
          bottom: viewportHeight * 0.35,
        ),
        itemCount: totalLines,
        itemBuilder: (context, index) {
          final seg = _segments[index];
          final isActive = index == activeIndex;
          final isPast = index < activeIndex;

          return RepaintBoundary(
            key: _lineKeys.putIfAbsent(index, () => GlobalKey()),
            child: _buildLineItem(
              index: index,
              segment: seg,
              isActive: isActive,
              isPast: isPast,
              totalDuration: totalDuration,
              totalLines: totalLines,
            ),
          );
        },
      ),
    );

    return Stack(
      children: [
        Positioned.fill(child: listView),

        if (_selectedPhraseText.isNotEmpty)
          Positioned(
            bottom: _userScrolledAway && widget.isPlaying ? 78 : 24,
            left: 0,
            right: 0,
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: ElevatedButton.icon(
                  onPressed: () {
                    final selected = _selectedPhraseText;
                    final sentenceContext = _selectedPhraseContext;
                    setState(() {
                      _selectedPhraseText = '';
                      _selectedPhraseContext = '';
                    });
                    widget.onTranslatePhrase(selected, sentenceContext);
                  },
                  icon: const Icon(Icons.translate_rounded, size: 18),
                  label: const Text('ترجمة النص المحدد'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 5,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                    textStyle: const TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),

        if (_userScrolledAway && widget.isPlaying)
          Positioned(
            bottom: 24,
            left: 0,
            right: 0,
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () {
                    _userInteractingWithScroll = false;
                    _autoResumeScrollTimer?.cancel();
                    _autoScrollToActive(force: true);
                  },
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.headphones_rounded,
                          color: Colors.white,
                          size: 16,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'متابعة الجملة الحالية',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'IBM',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildLineItem({
    required int index,
    required _TranscriptSegment segment,
    required bool isActive,
    required bool isPast,
    required double totalDuration,
    required int totalLines,
  }) {
    final words = segment.englishText
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final selectableLineText = words.map((word) => '$word ').join();

    int activeWordIndex = -1;
    if (isActive && segment.hasTiming) {
      // Slight 80ms lookahead keeps word highlight synchronized with spoken audio
      final cur = widget.currentSeconds + 0.08;
      for (int w = 0; w < segment.wordTimings.length; w++) {
        final wt = segment.wordTimings[w];
        if (cur >= wt.start && cur <= wt.end) {
          activeWordIndex = w;
          break;
        }
      }
      if (activeWordIndex == -1) {
        for (int w = 0; w < segment.wordTimings.length - 1; w++) {
          if (cur > segment.wordTimings[w].end &&
              cur < segment.wordTimings[w + 1].start) {
            activeWordIndex = w;
            break;
          }
        }
      }
      if (activeWordIndex == -1 && segment.wordTimings.isNotEmpty) {
        if (cur < segment.wordTimings.first.start) {
          activeWordIndex = 0;
        } else if (cur > segment.wordTimings.last.end) {
          activeWordIndex = segment.wordTimings.length - 1;
        }
      }
    } else if (isActive) {
      final lineDuration = totalDuration / totalLines;
      final lineStartSec = index * lineDuration;
      final lineProgress =
          ((widget.currentSeconds - lineStartSec) / lineDuration).clamp(
            0.0,
            1.0,
          );
      activeWordIndex = (lineProgress * words.length).floor().clamp(
        0,
        words.length - 1,
      );
    }

    final hasSpeaker = segment.speaker.isNotEmpty;
    final speakerColor = _colorForSpeaker(segment.speaker);
    final isDark =
        ThemeData.estimateBrightnessForColor(widget.pageColor) ==
        Brightness.dark;
    final wordHighlightBg = hasSpeaker
        ? speakerColor.withValues(alpha: isDark ? 0.35 : 0.22)
        : (isDark
              ? const Color(0xFFFDE047).withValues(alpha: 0.28)
              : const Color(0xFF4338CA).withValues(alpha: 0.16));
    final wordHighlightTextColor = isDark
        ? const Color(0xFFFEF08A)
        : (hasSpeaker ? speakerColor : const Color(0xFF312E81));

    final wordSpans = <InlineSpan>[];
    for (var wordIndex = 0; wordIndex < words.length; wordIndex++) {
      final rawWord = words[wordIndex];
      final normalized = normalizeNovelWord(rawWord);
      final isCurrentWord = isActive && wordIndex == activeWordIndex;
      final dictWord = widget.episode.wordDictionary[normalized];
      final hasDictionary = dictWord != null;
      final recognizer = _wordTapRecognizers.putIfAbsent(
        '${index}_$wordIndex',
        TapGestureRecognizer.new,
      );
      recognizer.onTap = () => widget.onWordTap(
        rawWord,
        dictWord,
        _lineKeys[index]!,
        segment.englishText,
      );
      wordSpans.add(
        TextSpan(
          text: '$rawWord ',
          recognizer: recognizer,
          style: TextStyle(
            backgroundColor: isCurrentWord
                ? wordHighlightBg
                : Colors.transparent,
            fontFamily: 'IBM',
            fontSize: widget.englishFontSize,
            fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
            color: isCurrentWord
                ? wordHighlightTextColor
                : (hasSpeaker
                      ? (isActive
                            ? speakerColor
                            : speakerColor.withValues(alpha: 0.65))
                      : (isActive
                            ? widget.textColor
                            : widget.textColor.withValues(alpha: 0.50))),
            decoration: hasDictionary
                ? TextDecoration.underline
                : TextDecoration.none,
            decorationColor: hasDictionary
                ? AppColors.primary.withValues(alpha: 0.6)
                : null,
            decorationStyle: TextDecorationStyle.dotted,
          ),
        ),
      );
    }

    return InkWell(
      onTap: () {
        double targetSec;
        if (segment.startSeconds != null) {
          targetSec = segment.startSeconds!;
        } else {
          final lineDuration = totalDuration / totalLines;
          targetSec = index * lineDuration;
        }
        widget.onLineTap?.call(targetSec);

        final keyContext = _lineKeys[index]?.currentContext;
        if (keyContext != null) {
          Scrollable.ensureVisible(
            keyContext,
            alignment: 0.5,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          );
        }
      },
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        margin: const EdgeInsets.only(bottom: 18),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isActive
              ? (hasSpeaker
                    ? speakerColor.withValues(alpha: isDark ? 0.16 : 0.09)
                    : widget.highlightColor.withValues(alpha: 0.14))
              : (hasSpeaker
                    ? speakerColor.withValues(alpha: isDark ? 0.05 : 0.03)
                    : Colors.transparent),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isActive
                ? (hasSpeaker
                      ? speakerColor.withValues(alpha: 0.55)
                      : widget.highlightColor.withValues(alpha: 0.40))
                : (hasSpeaker
                      ? speakerColor.withValues(alpha: 0.18)
                      : Colors.transparent),
            width: isActive ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Speaker Badge Header
            if (hasSpeaker) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: speakerColor.withValues(
                        alpha: isActive ? 0.22 : 0.12,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: speakerColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _labelForSpeaker(segment.speaker),
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: speakerColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isActive)
                    Icon(
                      Icons.graphic_eq_rounded,
                      size: 16,
                      color: speakerColor,
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],

            // English Line with Zero-Layout-Shift Highlighting (no word scaling!)
            Directionality(
              textDirection: TextDirection.ltr,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SelectableText.rich(
                  TextSpan(children: wordSpans),
                  textAlign: TextAlign.left,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: widget.englishFontSize,
                    color: widget.textColor,
                  ),
                  showCursor: false,
                  cursorColor: AppColors.primary,
                  selectionControls: materialTextSelectionControls,
                  onSelectionChanged: (selection, _) {
                    final selected = selection
                        .textInside(selectableLineText)
                        .trim();
                    if (selected == _selectedPhraseText &&
                        _selectedPhraseContext == segment.englishText) {
                      return;
                    }
                    setState(() {
                      _selectedPhraseText = selected;
                      _selectedPhraseContext = segment.englishText;
                    });
                  },
                  contextMenuBuilder: (context, editableTextState) {
                    return AdaptiveTextSelectionToolbar.buttonItems(
                      anchors: editableTextState.contextMenuAnchors,
                      buttonItems: [
                        ContextMenuButtonItem(
                          label: 'ترجمة المحدد',
                          onPressed: () {
                            final selectedText = editableTextState
                                .textEditingValue
                                .selection
                                .textInside(
                                  editableTextState.textEditingValue.text,
                                )
                                .trim();
                            editableTextState.hideToolbar();
                            if (selectedText.isNotEmpty) {
                              widget.onTranslatePhrase(
                                selectedText,
                                segment.englishText,
                              );
                            }
                          },
                        ),
                        ...editableTextState.contextMenuButtonItems,
                      ],
                    );
                  },
                ),
              ),
            ),

            // Arabic translation line, refreshed through Gemini for videos.
            if (widget.showTranslation) ...[
              const SizedBox(height: 10),
              if (segment.arabicText.isNotEmpty)
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 250),
                  opacity: isActive ? 1.0 : (isPast ? 0.65 : 0.45),
                  child: Text(
                    segment.arabicText,
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: widget.arabicFontSize,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                      color: isActive
                          ? widget.textColor.withValues(alpha: 0.92)
                          : widget.textColor.withValues(alpha: 0.55),
                      height: 1.45,
                    ),
                    textDirection: TextDirection.rtl,
                  ),
                )
              else
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'جاري الترجمة...',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: widget.arabicFontSize * 0.85,
                      fontStyle: FontStyle.italic,
                      color: widget.textColor.withValues(alpha: 0.35),
                    ),
                    textDirection: TextDirection.rtl,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
