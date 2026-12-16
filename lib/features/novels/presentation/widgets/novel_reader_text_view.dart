import 'dart:async';
import 'dart:math' as math;
import 'novel_icons.dart';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../domain/novel_entities.dart';
import '../../domain/novel_text_alignment.dart';
import '../../domain/novel_word_normalizer.dart';
import '../../data/novel_paragraph_translation_service.dart';
import '../../../core/services/gemini_batch_translation_service.dart';
import '../../../core/services/shared_translation_cache_service.dart';

typedef NovelWordOpenCallback =
    void Function(
      String word,
      GlobalKey anchorKey,
      int sourceStart,
      int sourceEnd,
    );
typedef NovelNoteOpenCallback =
    void Function(String word, GlobalKey anchorKey, String note);
typedef NovelSelectedTextCallback = void Function(String text, Offset? anchor);

class NovelReaderTextView extends StatefulWidget {
  const NovelReaderTextView({
    super.key,
    required this.chapter,
    required this.scrollController,
    required this.englishFontSize,
    required this.arabicFontSize,
    required this.textColor,
    required this.highlightColor,
    required this.highlightedWords,
    required this.chapterNotes,
    required this.wordKeys,
    required this.activeWordStart,
    required this.activeWordEnd,
    required this.onOpenWord,
    required this.onOpenNote,
    required this.onTranslateSelection,
    required this.onShowChrome,
    this.pageColor = Colors.white,
    this.primaryColor = AppColors.primary,
    this.evidenceStart,
    this.evidenceEnd,
    this.showArabicTranslation = true,
    this.preferGeminiTranslations = true,
    this.translationService,
  });

  final NovelChapter chapter;
  final ScrollController scrollController;
  final double englishFontSize;
  final double arabicFontSize;
  final Color textColor;
  final Color highlightColor;
  final Set<String> highlightedWords;
  final Map<String, String> chapterNotes;
  final Map<int, GlobalKey> wordKeys;
  final int? activeWordStart;
  final int? activeWordEnd;
  final NovelWordOpenCallback onOpenWord;
  final NovelNoteOpenCallback onOpenNote;
  final NovelSelectedTextCallback onTranslateSelection;
  final VoidCallback onShowChrome;
  final Color pageColor;
  final Color primaryColor;
  final int? evidenceStart;
  final int? evidenceEnd;
  final bool showArabicTranslation;
  final bool preferGeminiTranslations;
  final NovelParagraphTranslationService? translationService;

  @override
  State<NovelReaderTextView> createState() => _NovelReaderTextViewState();
}

class _NovelReaderTextViewState extends State<NovelReaderTextView> {
  static const int _batchSize = 12;
  bool _batchWorkerRunning = false;

  // Cached alignment results — recomputed only when the chapter changes.
  String? _cachedChapterId;
  List<String> _englishLines = const [];
  List<String> _arabicLines = const [];
  List<int> _lineOffsets = const [];
  String? _selectedText;
  final Map<String, String> _generatedTranslations = {};
  final Set<String> _pendingTranslations = {};
  final Set<String> _failedTranslations = {};
  final Map<int, BuildContext> _mountedParagraphContexts = {};
  int _anchorParagraphIndex = 0;
  Timer? _scrollDebounce;
  bool _windowPumpScheduled = false;
  bool _sharedPublishStarted = false;
  bool _sharedLookupComplete = false;

  NovelParagraphTranslationService get _translator =>
      widget.translationService ?? NovelParagraphTranslationService.instance;

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_onScroll);
    _ensureAlignmentCached();
    unawaited(_warmUpAndKickOff());
  }

  @override
  void didUpdateWidget(covariant NovelReaderTextView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scrollController != oldWidget.scrollController) {
      oldWidget.scrollController.removeListener(_onScroll);
      widget.scrollController.addListener(_onScroll);
    }

    if (widget.chapter.id != oldWidget.chapter.id) {
      _anchorParagraphIndex = 0;
      _mountedParagraphContexts.clear();
      _pendingTranslations.clear();
      _failedTranslations.clear();
      _generatedTranslations.clear();
      _sharedPublishStarted = false;
      _sharedLookupComplete = false;
      _ensureAlignmentCached();
      unawaited(_warmUpAndKickOff());
      return;
    }

    if (widget.activeWordStart != oldWidget.activeWordStart &&
        widget.activeWordStart != null) {
      final activeIdx = _paragraphIndexForOffset(widget.activeWordStart!);
      if (activeIdx != null && activeIdx > _anchorParagraphIndex) {
        _advanceAnchorTo(activeIdx);
      }
    }

    if (widget.showArabicTranslation && !oldWidget.showArabicTranslation) {
      _scheduleTranslationWindow();
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_onScroll);
    _scrollDebounce?.cancel();
    _mountedParagraphContexts.clear();
    super.dispose();
  }

  Future<void> _warmUpAndKickOff() async {
    final chapterId = widget.chapter.id;
    await _translator.warmUp();
    if (!mounted || _cachedChapterId != chapterId) return;

    var hydrated = false;
    for (var i = 0; i < _englishLines.length; i++) {
      if ((widget.preferGeminiTranslations || _arabicLines[i].trim().isEmpty) &&
          _englishLines[i].trim().isNotEmpty) {
        final source = _englishLines[i];
        final cached = _translator.getCachedSync(source);
        if (cached != null &&
            cached.isNotEmpty &&
            _generatedTranslations[source] != cached) {
          _generatedTranslations[source] = cached;
          hydrated = true;
        }
      }
    }
    if (hydrated && mounted) {
      setState(() {});
    }
    final indices = [
      for (var i = 0; i < _englishLines.length; i++)
        if (_englishLines[i].trim().isNotEmpty) i,
    ];
    final shared = await SharedTranslationCacheService.instance.load(
      kind: 'novel',
      id: chapterId,
      sources: [for (final i in indices) _englishLines[i]],
    );
    if (!mounted || _cachedChapterId != chapterId) return;
    _sharedLookupComplete = true;
    if (shared != null) {
      for (var i = 0; i < indices.length; i++) {
        _generatedTranslations[_englishLines[indices[i]]] = shared[i];
      }
      _sharedPublishStarted = true;
      setState(() {});
    }
    _publishSharedTranslation();
    if (widget.showArabicTranslation) {
      _scheduleTranslationWindow();
    }
  }

  void _publishSharedTranslation() {
    if (_sharedPublishStarted) return;
    final sources = _englishLines.where((line) => line.trim().isNotEmpty).toList();
    if (sources.isEmpty ||
        sources.any((source) => (_generatedTranslations[source] ?? '').trim().isEmpty)) {
      return;
    }
    _sharedPublishStarted = true;
    unawaited(SharedTranslationCacheService.instance.publish(
      kind: 'novel',
      id: widget.chapter.id,
      sources: sources,
      translations: [for (final source in sources) _generatedTranslations[source]!],
    ));
  }

  void _onScroll() {
    if (!widget.showArabicTranslation) return;
    _scrollDebounce?.cancel();
    _scrollDebounce = Timer(
      const Duration(milliseconds: 140),
      _updateAnchorFromScroll,
    );
  }

  void _updateAnchorFromScroll() {
    if (!mounted ||
        !widget.showArabicTranslation ||
        _mountedParagraphContexts.isEmpty) {
      return;
    }

    final pos = widget.scrollController.hasClients
        ? widget.scrollController.position
        : null;
    if (pos != null && pos.maxScrollExtent - pos.pixels <= 40) {
      final lastIdx = _englishLines.length - 1;
      if (lastIdx >= 0 && lastIdx != _anchorParagraphIndex) {
        _advanceAnchorTo(lastIdx);
      }
      return;
    }

    final viewportHeight = MediaQuery.sizeOf(context).height;
    final finishThresholdY = viewportHeight * 0.28;
    final indices = _mountedParagraphContexts.keys.toList()..sort();

    int? firstReadingIdx;
    for (final idx in indices) {
      final ctx = _mountedParagraphContexts[idx];
      if (ctx == null || !ctx.mounted) continue;
      final renderObj = ctx.findRenderObject();
      if (renderObj is! RenderBox ||
          !renderObj.attached ||
          !renderObj.hasSize) {
        continue;
      }
      final topLeft = renderObj.localToGlobal(Offset.zero);
      final bottomY = topLeft.dy + renderObj.size.height;
      if (bottomY > finishThresholdY) {
        firstReadingIdx = idx;
        break;
      }
    }

    if (firstReadingIdx != null && firstReadingIdx != _anchorParagraphIndex) {
      _advanceAnchorTo(firstReadingIdx);
    }
  }

  int? _paragraphIndexForOffset(int offset) {
    if (_lineOffsets.isEmpty) return null;
    var low = 0;
    var high = _lineOffsets.length - 1;
    var best = 0;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (_lineOffsets[mid] <= offset) {
        best = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return best;
  }

  void _advanceAnchorTo(int nextIndex) {
    final clamped = nextIndex
        .clamp(0, math.max(0, _englishLines.length - 1))
        .toInt();
    if (clamped == _anchorParagraphIndex) return;
    _anchorParagraphIndex = clamped;
    _scheduleTranslationWindow();
  }

  void _scheduleTranslationWindow() {
    if (!mounted ||
        !_sharedLookupComplete ||
        !widget.showArabicTranslation ||
        _windowPumpScheduled) {
      return;
    }
    _windowPumpScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _windowPumpScheduled = false;
      if (!mounted || !widget.showArabicTranslation) return;
      _pumpTranslationWindow();
    });
  }

  void _pumpTranslationWindow() {
    if (_englishLines.isEmpty) return;
    if (_batchWorkerRunning) return;
    unawaited(_runTranslationWindow());
  }

  Future<void> _runTranslationWindow() async {
    _batchWorkerRunning = true;
    final chapterId = widget.chapter.id;
    final first = (_anchorParagraphIndex ~/ _batchSize) * _batchSize;
    var cursor = first;
    var wrapped = false;
    try {
      while (mounted && widget.chapter.id == chapterId) {
        if (!mounted ||
            widget.chapter.id != chapterId ||
            !widget.showArabicTranslation) {
          return;
        }
        if (cursor >= _englishLines.length) {
          if (wrapped) break;
          cursor = 0;
          wrapped = true;
        }
        final indices = <int>[];
        var lineCount = 0;
        var nextCursor = cursor;
        for (var i = cursor;
            i < _englishLines.length && indices.length < _batchSize;
            i++) {
          final source = _englishLines[i];
          final lines = source.split('\n').length;
          if (indices.isNotEmpty && lineCount + lines > 15) break;
          nextCursor = i + 1;
          if (source.trim().isEmpty ||
              (!widget.preferGeminiTranslations &&
                  _arabicLines[i].trim().isNotEmpty) ||
              _generatedTranslations.containsKey(source) ||
              _failedTranslations.contains(source)) {
            continue;
          }
          final cached = _translator.getCachedSync(source);
          if (cached != null && cached.isNotEmpty) {
            _generatedTranslations[source] = cached;
          } else if (!_generatedTranslations.containsKey(source) &&
              !_failedTranslations.contains(source)) {
            indices.add(i);
            _pendingTranslations.add(source);
            lineCount += lines;
          }
        }
        if (indices.isEmpty) {
          cursor = nextCursor > cursor ? nextCursor : _englishLines.length;
          continue;
        }
        if (mounted) setState(() {});
        final sources = [for (final i in indices) _englishLines[i]];
        final contextStart = math.max(0, indices.first - 2);
        final contextEnd = math.min(indices.last + 3, _englishLines.length);
        final targetIndices = indices.toSet();
        final surroundingContext = [
          for (var i = contextStart; i < contextEnd; i++)
            if (!targetIndices.contains(i)) _englishLines[i],
        ].where((line) => line.trim().isNotEmpty).join('\n');
        final gemini = await GeminiBatchTranslationService.translate(
          context,
          sources,
          surroundingContext: surroundingContext,
        );
        final translations = gemini ??
            (widget.preferGeminiTranslations
                ? List<String>.filled(sources.length, '')
                : await Future.wait([
                    for (final source in sources)
                      _translator.translateFallbackUncached(source),
                  ]));
        for (var j = 0; j < indices.length; j++) {
          if (!mounted || widget.chapter.id != chapterId) return;
          final source = sources[j];
          final translated = translations[j];
          if (translated.isNotEmpty) {
            _generatedTranslations[source] = translated;
            if (gemini != null) {
              _failedTranslations.remove(source);
            } else if (widget.preferGeminiTranslations) {
              _failedTranslations.add(source);
            }
          } else if (!widget.preferGeminiTranslations || gemini != null) {
            _failedTranslations.add(source);
          }
          _pendingTranslations.remove(source);
        }
        if (gemini != null) {
          unawaited(_translator.cacheTranslations({
            for (var j = 0; j < sources.length; j++) sources[j]: gemini[j],
          }));
        }
        if (mounted) setState(() {});
        _publishSharedTranslation();
        if (gemini == null && widget.preferGeminiTranslations) break;
        cursor = nextCursor;
        await WidgetsBinding.instance.endOfFrame;
      }
    } finally {
      _batchWorkerRunning = false;
      if (mounted &&
          (widget.chapter.id != chapterId ||
              (_anchorParagraphIndex ~/ _batchSize) * _batchSize != first)) {
        _scheduleTranslationWindow();
      }
    }
  }

  Future<void> _translateMissing(String source) async {
    if (!_pendingTranslations.add(source)) return;
    _failedTranslations.remove(source);
    if (mounted) setState(() {});
    try {
      final sourceIndex = _englishLines.indexOf(source);
      final contextStart = math.max(0, sourceIndex - 2);
      final contextEnd = math.min(_englishLines.length, sourceIndex + 3);
      final surroundingContext = [
        for (var i = contextStart; i < contextEnd; i++)
          if (i != sourceIndex) _englishLines[i],
      ].where((line) => line.trim().isNotEmpty).join('\n');
      final gemini = mounted
          ? await GeminiBatchTranslationService.translate(
              context,
              [source],
              surroundingContext: surroundingContext,
            )
          : null;
      final translated = gemini == null
          ? (widget.preferGeminiTranslations
                ? ''
                : await _translator.translateFallbackUncached(source))
          : gemini.first;
      if (!mounted) return;
      if (translated.isNotEmpty) {
        _generatedTranslations[source] = translated;
        if (gemini != null) {
          _failedTranslations.remove(source);
          unawaited(_translator.cacheTranslation(source, translated));
          _publishSharedTranslation();
        } else if (widget.preferGeminiTranslations) {
          _failedTranslations.add(source);
        }
      } else if (!widget.preferGeminiTranslations || gemini != null) {
        _failedTranslations.add(source);
      }
    } catch (_) {
      if (mounted) _failedTranslations.add(source);
    } finally {
      _pendingTranslations.remove(source);
      if (mounted) setState(() {});
    }
  }

  void _ensureAlignmentCached() {
    if (_cachedChapterId == widget.chapter.id) return;
    _cachedChapterId = widget.chapter.id;
    final alignedLines = alignNovelText(
      widget.chapter.text,
      widget.chapter.translation,
    );
    _englishLines = alignedLines.map((line) => line.$1).toList();
    _arabicLines = alignedLines.map((line) => line.$2).toList();
    var searchFrom = 0;
    final offsets = <int>[];
    for (final line in _englishLines) {
      final offset = widget.chapter.text.indexOf(line, searchFrom);
      offsets.add(offset < 0 ? searchFrom : offset);
      searchFrom = (offset < 0 ? searchFrom : offset) + line.length;
    }
    _lineOffsets = offsets;
    for (var i = 0; i < _englishLines.length; i++) {
      if ((widget.preferGeminiTranslations || _arabicLines[i].trim().isEmpty) &&
          _englishLines[i].trim().isNotEmpty) {
        final source = _englishLines[i];
        final cached = _translator.getCachedSync(source);
        if (cached != null && cached.isNotEmpty) {
          _generatedTranslations[source] = cached;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    _ensureAlignmentCached();

    final themeColor = widget.primaryColor;
    final isDark =
        ThemeData.estimateBrightnessForColor(widget.pageColor) ==
        Brightness.dark;

    // Guaranteed High Contrast & Harmonious Rule Color:
    // Deriving the line directly between pageColor and textColor guarantees
    // that the line will NEVER blend into the page or clash with any custom background.
    final baseRule = Color.lerp(
      widget.pageColor,
      widget.textColor,
      isDark ? 0.22 : 0.14,
    )!;
    final notebookRuleColor = Color.lerp(baseRule, themeColor, 0.22)!;

    // Ensure Chapter Title contrast against pageColor:
    final titleLum = themeColor.computeLuminance();
    final pageLum = widget.pageColor.computeLuminance();
    final titleRatio =
        (math.max(titleLum, pageLum) + 0.05) /
        (math.min(titleLum, pageLum) + 0.05);
    final effectiveTitleColor = titleRatio >= 3.0
        ? themeColor
        : (isDark ? const Color(0xFFDDD6FE) : const Color(0xFF581C87));

    return SelectionArea(
      onSelectionChanged: (selection) {
        _selectedText = selection?.plainText;
      },
      contextMenuBuilder: _buildSelectionMenu,
      child: CustomScrollView(
        // Keep a small render window around the viewport. Paragraphs outside
        // it stay virtualized, which keeps long novels smooth on low-memory
        // devices while still preventing visible pop-in during scrolling.
        scrollCacheExtent: ScrollCacheExtent.pixels(1200),
        controller: widget.scrollController,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              math.max(260.0, MediaQuery.sizeOf(context).height * 0.45),
            ),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 26),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Chapter order badge if available
                          if (widget.chapter.order > 0)
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: effectiveTitleColor.withValues(
                                  alpha: isDark ? 0.20 : 0.08,
                                ),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: effectiveTitleColor.withValues(
                                    alpha: isDark ? 0.35 : 0.20,
                                  ),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  NovelIcon(
                                    NovelIconKind.menuBookRounded,
                                    size: 13,
                                    color: effectiveTitleColor,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'الفصل ${widget.chapter.order}',
                                    style: TextStyle(
                                      fontFamily: 'IBM',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: effectiveTitleColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          // Chapter Title in novel's primary theme color
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                widget.chapter.title,
                                textAlign: TextAlign.left,
                                style: TextStyle(
                                  fontSize: 23,
                                  fontWeight: FontWeight.w800,
                                  fontFamily: 'IBM',
                                  color: effectiveTitleColor,
                                  height: 1.28,
                                  letterSpacing: 0.1,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),

                          if (widget.chapter.hasRecordedAudioConfigured &&
                              !widget.chapter.hasTextSynchronization)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                'المزامنة النصية غير متوفرة لهذا الفصل؛ يمكنك الاستماع للصوت.',
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  fontSize: 12,
                                  color: effectiveTitleColor,
                                ),
                              ),
                            ),

                          // Distinctive stylish underline below chapter title
                          Row(
                            children: [
                              Container(
                                width: 52,
                                height: 3.5,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      effectiveTitleColor,
                                      effectiveTitleColor.withValues(
                                        alpha: 0.8,
                                      ),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(3),
                                  boxShadow: [
                                    BoxShadow(
                                      color: effectiveTitleColor.withValues(
                                        alpha: 0.35,
                                      ),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1.5),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                width: 14,
                                height: 3.5,
                                decoration: BoxDecoration(
                                  color: effectiveTitleColor.withValues(
                                    alpha: 0.45,
                                  ),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Container(
                                width: 5,
                                height: 3.5,
                                decoration: BoxDecoration(
                                  color: effectiveTitleColor.withValues(
                                    alpha: 0.25,
                                  ),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Container(
                                  height: 1,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        effectiveTitleColor.withValues(
                                          alpha: 0.22,
                                        ),
                                        effectiveTitleColor.withValues(
                                          alpha: 0.0,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (widget.chapter.summaryPoints.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            _ChapterQuickBriefCard(
                              points: widget.chapter.summaryPoints,
                              isDark: isDark,
                              accentColor: effectiveTitleColor,
                            ),
                          ],
                        ],
                      ),
                    );
                  }

                  final lineIndex = (index - 1) ~/ 2;
                  if ((index - 1).isEven) {
                    return RepaintBoundary(
                      child: _ParagraphPositionTracker(
                        index: lineIndex,
                        registry: _mountedParagraphContexts,
                        child: _EnglishLine(
                          line: _englishLines[lineIndex],
                          sourceOffset: _lineOffsets[lineIndex],
                          fontSize: widget.englishFontSize,
                          textColor: widget.textColor,
                          highlightColor: widget.highlightColor,
                          highlightedWords: widget.highlightedWords,
                          chapterNotes: widget.chapterNotes,
                          wordKeys: widget.wordKeys,
                          activeWordStart: widget.activeWordStart,
                          activeWordEnd: widget.activeWordEnd,
                          evidenceStart: widget.evidenceStart,
                          evidenceEnd: widget.evidenceEnd,
                          pageColor: widget.pageColor,
                          primaryColor: themeColor,
                          ruleColor: notebookRuleColor,
                          onOpenWord: widget.onOpenWord,
                          onOpenNote: widget.onOpenNote,
                          onShowChrome: widget.onShowChrome,
                        ),
                      ),
                    );
                  }

                  if (!widget.showArabicTranslation) {
                    return const SizedBox(height: 12);
                  }

                  if (lineIndex >= _arabicLines.length) {
                    return const SizedBox.shrink();
                  }

                  final source = _englishLines[lineIndex];
                  final translation = widget.preferGeminiTranslations
                      ? (_generatedTranslations[source] ?? '')
                      : (_arabicLines[lineIndex].isNotEmpty
                            ? _arabicLines[lineIndex]
                            : (_generatedTranslations[source] ?? ''));
                  final isTranslating = _pendingTranslations.contains(source);
                  final hasFailed = _failedTranslations.contains(source);

                  return RepaintBoundary(
                    child: Padding(
                      padding: const EdgeInsets.only(
                        top: 8,
                        bottom: 22,
                        left: 10,
                      ),
                      child: GestureDetector(
                        onTap: () {
                          if (hasFailed) {
                            unawaited(_translateMissing(source));
                          } else {
                            widget.onShowChrome();
                          }
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (translation.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Text(
                                      isTranslating &&
                                              widget.preferGeminiTranslations
                                          ? 'جارٍ تدقيق الترجمة'
                                          : 'ترجمة',
                                      style: TextStyle(
                                        fontFamily: 'IBM',
                                        color: widget.textColor.withValues(
                                          alpha: .48,
                                        ),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    NovelIcon(
                                      NovelIconKind.translateRounded,
                                      size: 13,
                                      color: widget.textColor.withValues(
                                        alpha: .48,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (translation.isNotEmpty)
                              Text(
                                translation,
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  color: widget.textColor.withValues(
                                    alpha: .72,
                                  ),
                                  fontSize: widget.arabicFontSize,
                                  height: 1.6,
                                ),
                                textAlign: TextAlign.right,
                              )
                            else if (isTranslating)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(
                                    'جاري ترجمة الفقرة...',
                                    style: TextStyle(
                                      fontFamily: 'IBM',
                                      color: widget.textColor.withValues(
                                        alpha: .48,
                                      ),
                                      fontSize: math.max(
                                        12.0,
                                        widget.arabicFontSize - 2,
                                      ),
                                      height: 1.5,
                                    ),
                                    textAlign: TextAlign.right,
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 12,
                                    height: 12,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.6,
                                      color: widget.textColor.withValues(
                                        alpha: .48,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            else if (hasFailed)
                              Text(
                                'تعذرت الترجمة مؤقتاً — اضغط للمحاولة مجدداً',
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  color: widget.textColor.withValues(
                                    alpha: .45,
                                  ),
                                  fontSize: math.max(
                                    12.0,
                                    widget.arabicFontSize - 2,
                                  ),
                                  height: 1.5,
                                ),
                                textAlign: TextAlign.right,
                              )
                            else
                              Text(
                                'تُترجم تلقائياً عند القراءة...',
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  color: widget.textColor.withValues(
                                    alpha: .35,
                                  ),
                                  fontSize: math.max(
                                    12.0,
                                    widget.arabicFontSize - 2,
                                  ),
                                  height: 1.5,
                                ),
                                textAlign: TextAlign.right,
                              ),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    ),
                  );
                },
                childCount: 1 + _englishLines.length * 2,
                addAutomaticKeepAlives: false,
                addRepaintBoundaries: true,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionMenu(
    BuildContext context,
    SelectableRegionState selectionState,
  ) {
    final selectedText = _selectedText?.trim();
    final anchors = selectionState.contextMenuAnchors;
    final primaryAnchor = anchors.primaryAnchor;
    final secondaryAnchor = anchors.secondaryAnchor;
    final selectionAnchor = secondaryAnchor == null
        ? primaryAnchor
        : Offset(
            (primaryAnchor.dx + secondaryAnchor.dx) / 2,
            math.min(primaryAnchor.dy, secondaryAnchor.dy),
          );
    final buttons = <ContextMenuButtonItem>[];
    if (selectedText != null && selectedText.isNotEmpty) {
      buttons.add(
        ContextMenuButtonItem(
          label: 'ترجمة النص المحدد',
          onPressed: () =>
              widget.onTranslateSelection(selectedText, selectionAnchor),
        ),
      );
    }
    buttons.addAll(selectionState.contextMenuButtonItems);
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: selectionState.contextMenuAnchors,
      buttonItems: buttons,
    );
  }
}

/// Paints horizontal notebook ruled lines under each wrapped row of words.
class _NotebookRuledLinesPainter extends CustomPainter {
  const _NotebookRuledLinesPainter({
    required this.lineColor,
    required this.rowHeight,
    required this.runSpacing,
    required this.topOffset,
  });

  final Color lineColor;
  final double rowHeight;
  final double runSpacing;
  final double topOffset;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.height <= 0 || size.width <= 0) return;

    final paint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final rowStep = rowHeight + runSpacing;
    if (rowStep <= 0) return;

    // The line sits right under each row of words, safely below letter descenders
    final lineFirstY = topOffset + rowHeight + 2.0;

    for (
      double y = lineFirstY;
      y <= size.height + (rowHeight * 0.4);
      y += rowStep
    ) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _NotebookRuledLinesPainter oldDelegate) {
    return oldDelegate.lineColor != lineColor ||
        oldDelegate.rowHeight != rowHeight ||
        oldDelegate.runSpacing != runSpacing ||
        oldDelegate.topOffset != topOffset;
  }
}

class _EnglishLine extends StatelessWidget {
  const _EnglishLine({
    required this.line,
    required this.sourceOffset,
    required this.fontSize,
    required this.textColor,
    required this.highlightColor,
    required this.highlightedWords,
    required this.chapterNotes,
    required this.wordKeys,
    required this.activeWordStart,
    required this.activeWordEnd,
    this.evidenceStart,
    this.evidenceEnd,
    required this.onOpenWord,
    required this.onOpenNote,
    required this.onShowChrome,
    required this.pageColor,
    required this.primaryColor,
    required this.ruleColor,
  });

  final String line;
  final int sourceOffset;
  final double fontSize;
  final Color textColor;
  final Color highlightColor;
  final Set<String> highlightedWords;
  final Map<String, String> chapterNotes;
  final Map<int, GlobalKey> wordKeys;
  final int? activeWordStart;
  final int? activeWordEnd;
  final int? evidenceStart;
  final int? evidenceEnd;
  final NovelWordOpenCallback onOpenWord;
  final NovelNoteOpenCallback onOpenNote;
  final VoidCallback onShowChrome;
  final Color pageColor;
  final Color primaryColor;
  final Color ruleColor;

  @override
  Widget build(BuildContext context) {
    final words = RegExp(r'\S+').allMatches(line).toList(growable: false);
    const textHeightMultiplier = 1.55;
    const runSpacing = 12.0;
    const topOffset = 6.0;
    final rowHeight = fontSize * textHeightMultiplier;
    final notebookRuleColor = ruleColor;

    final isSentenceSpeaking =
        activeWordStart != null &&
        activeWordEnd != null &&
        activeWordStart! >= sourceOffset &&
        activeWordStart! < sourceOffset + line.length;

    return Container(
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: isSentenceSpeaking
                ? primaryColor.withValues(alpha: 0.85)
                : primaryColor.withValues(alpha: 0.20),
            width: isSentenceSpeaking ? 2.5 : 1.5,
          ),
        ),
      ),
      padding: const EdgeInsets.only(left: 10),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Wrap(
          alignment: WrapAlignment.start,
          runAlignment: WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 0,
          runSpacing: runSpacing,
          children: [
            for (var wordIndex = 0; wordIndex < words.length; wordIndex++)
              Builder(
                builder: (wordContext) {
                  final match = words[wordIndex];
                  final start = sourceOffset + match.start;
                  final end = sourceOffset + match.end;
                  final key = wordKeys.putIfAbsent(start, GlobalKey.new);
                  final word = match.group(0)!;
                  final separator = wordIndex + 1 < words.length
                      ? line.substring(match.end, words[wordIndex + 1].start)
                      : '';
                  final isSpeaking =
                      start == activeWordStart &&
                      activeWordEnd != null &&
                      activeWordEnd! > start &&
                      activeWordEnd! <= end;
                  final isHighlighted = highlightedWords.contains(
                    normalizeNovelWord(word),
                  );
                  final isEvidence =
                      evidenceStart != null &&
                      evidenceEnd != null &&
                      end > evidenceStart! &&
                      start < evidenceEnd!;
                  final note = chapterNotes[normalizeNovelWord(word)];
                  return GestureDetector(
                    key: key,
                    onTap: () {
                      onShowChrome();
                      onOpenWord(word, key, start, end);
                    },
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: topOffset),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 2.5,
                            vertical: 1.5,
                          ),
                          decoration:
                              !isSpeaking && !isHighlighted && !isEvidence
                              ? null
                              : BoxDecoration(
                                  color: isSpeaking
                                      ? highlightColor
                                      : isEvidence
                                      ? const Color(
                                          0xFF10B981,
                                        ).withValues(alpha: 0.28)
                                      : highlightColor.withValues(alpha: .52),
                                  borderRadius: BorderRadius.circular(4),
                                  border: isEvidence && !isSpeaking
                                      ? Border(
                                          bottom: BorderSide(
                                            color: const Color(0xFF059669),
                                            width: 1.8,
                                          ),
                                        )
                                      : null,
                                  boxShadow: isSpeaking
                                      ? [
                                          BoxShadow(
                                            color: highlightColor.withValues(
                                              alpha: 0.4,
                                            ),
                                            blurRadius: 3,
                                          ),
                                        ]
                                      : null,
                                ),
                          child: Text(
                            '$word$separator',
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: fontSize,
                              height: textHeightMultiplier,
                              color: textColor,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (note != null)
                          PositionedDirectional(
                            top: topOffset - 5,
                            end: -3,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                onShowChrome();
                                onOpenNote(word, key, note);
                              },
                              child: Container(
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  color: const Color(0xffffc94a),
                                  borderRadius: BorderRadius.circular(3.5),
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 1,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Colors.black26,
                                      blurRadius: 2,
                                      offset: Offset(0, 1),
                                    ),
                                  ],
                                ),
                                child: const NovelIcon(
                                  NovelIconKind.noteRounded,
                                  size: 9.5,
                                  color: Color(0xff5d4037),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _ChapterQuickBriefCard extends StatefulWidget {
  const _ChapterQuickBriefCard({
    required this.points,
    required this.isDark,
    required this.accentColor,
  });

  final List<String> points;
  final bool isDark;
  final Color accentColor;

  @override
  State<_ChapterQuickBriefCard> createState() => _ChapterQuickBriefCardState();
}

class _ChapterQuickBriefCardState extends State<_ChapterQuickBriefCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFF8FAFC);
    final border = widget.isDark
        ? Colors.white.withValues(alpha: 0.16)
        : const Color(0xFFE2E8F0);
    final titleColor = widget.isDark ? Colors.white : const Color(0xFF0F172A);
    final bodyColor = widget.isDark
        ? Colors.white.withValues(alpha: 0.86)
        : const Color(0xFF334155);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Column(
          children: [
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: widget.accentColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Center(
                        child: NovelIcon(
                          NovelIconKind.summarizeRounded,
                          size: 16,
                          color: widget.accentColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'ملخص سريع للفصل (${widget.points.length} نقاط)',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: titleColor,
                        ),
                      ),
                    ),
                    NovelIcon(
                      _expanded
                          ? NovelIconKind.expandLessRounded
                          : NovelIconKind.expandMoreRounded,
                      size: 20,
                      color: bodyColor,
                    ),
                  ],
                ),
              ),
            ),
            if (_expanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Divider(height: 1, color: border),
                    const SizedBox(height: 10),
                    for (var i = 0; i < widget.points.length; i++)
                      Padding(
                        padding: EdgeInsets.only(
                          bottom: i == widget.points.length - 1 ? 0 : 7,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${i + 1}.',
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: widget.accentColor,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                widget.points[i],
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  fontSize: 12.5,
                                  height: 1.5,
                                  color: bodyColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ParagraphPositionTracker extends StatefulWidget {
  const _ParagraphPositionTracker({
    required this.index,
    required this.registry,
    required this.child,
  });

  final int index;
  final Map<int, BuildContext> registry;
  final Widget child;

  @override
  State<_ParagraphPositionTracker> createState() =>
      _ParagraphPositionTrackerState();
}

class _ParagraphPositionTrackerState extends State<_ParagraphPositionTracker> {
  @override
  void initState() {
    super.initState();
    widget.registry[widget.index] = context;
  }

  @override
  void didUpdateWidget(covariant _ParagraphPositionTracker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      if (oldWidget.registry[oldWidget.index] == context) {
        oldWidget.registry.remove(oldWidget.index);
      }
      widget.registry[widget.index] = context;
    }
  }

  @override
  void dispose() {
    if (widget.registry[widget.index] == context) {
      widget.registry.remove(widget.index);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
