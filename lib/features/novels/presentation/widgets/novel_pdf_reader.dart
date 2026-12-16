import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

/// Shows the same selectable PDF engine used by the lecture reader while the
/// novel player remains visible below it, and highlights the currently spoken
/// word on the active page.
class NovelPdfReader extends StatefulWidget {
  const NovelPdfReader({
    super.key,
    required this.path,
    required this.pageOffsets,
    required this.activeTextOffset,
    required this.onTranslateSelection,
    this.activeTextEnd,
    this.highlightColor = const Color(0xFFFDE68A),
  });

  final String path;
  final List<int> pageOffsets;
  final int? activeTextOffset;
  final void Function(String text, Offset? anchor, String? context)
  onTranslateSelection;
  final int? activeTextEnd;
  final Color highlightColor;

  @override
  State<NovelPdfReader> createState() => _NovelPdfReaderState();
}

class _NovelPdfReaderState extends State<NovelPdfReader> {
  final PdfViewerController _controller = PdfViewerController();
  final Map<int, PdfPageRawText?> _pageTextCache = {};
  PdfPage? _visiblePage;
  final Set<int> _loadingPages = {};
  int _documentGeneration = 0;
  int? _lastPage;

  @override
  void didUpdateWidget(covariant NovelPdfReader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _documentGeneration++;
      _lastPage = null;
      _pageTextCache.clear();
      _visiblePage = null;
      _loadingPages.clear();
    }
    final page = _pageForOffset(widget.activeTextOffset);
    if (page == null || page == _lastPage) return;
    _lastPage = page;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_goToPage(page));
    });
  }

  int? _pageForOffset(int? offset) {
    if (offset == null || widget.pageOffsets.isEmpty) return null;
    var low = 0;
    var high = widget.pageOffsets.length - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (widget.pageOffsets[middle] <= offset) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low + 1;
  }

  Future<void> _goToPage(int page) async {
    try {
      await _controller.goToPage(pageNumber: page);
    } catch (_) {
      // The PDF may still be opening on the first narration update.
    }
  }

  void _ensurePageTextLoaded(PdfPage page) {
    final pageNumber = page.pageNumber;
    if (_pageTextCache.containsKey(pageNumber) ||
        _loadingPages.contains(pageNumber)) {
      return;
    }
    _loadingPages.add(pageNumber);
    final generation = _documentGeneration;
    unawaited(
      page
          .loadText()
          .then((pageText) {
            if (generation == _documentGeneration) {
              _loadingPages.remove(pageNumber);
            }
            if (!mounted || generation != _documentGeneration) return;
            setState(() {
              if (pageText != null) {
                _pageTextCache.remove(pageNumber);
                _pageTextCache[pageNumber] = pageText;
                while (_pageTextCache.length > 3) {
                  _pageTextCache.remove(_pageTextCache.keys.first);
                }
              }
            });
          })
          .catchError((_) {
            if (generation == _documentGeneration) {
              _loadingPages.remove(pageNumber);
            }
          }),
    );
  }

  Future<String?> _selectionContext(String selectedText) async {
    final page = _visiblePage;
    if (page == null) return null;
    var pageText = _pageTextCache[page.pageNumber];
    if (pageText == null) {
      try {
        pageText = await page.loadText();
        if (mounted && pageText != null) {
          _pageTextCache[page.pageNumber] = pageText;
        }
      } catch (_) {
        return null;
      }
    }
    final text = pageText?.fullText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text == null || text.isEmpty) return null;
    final index = text.toLowerCase().indexOf(selectedText.toLowerCase());
    if (index < 0) return text.length <= 500 ? text : text.substring(0, 500);
    // Include the surrounding sentences/lines so Gemini can infer the word's
    // intended meaning from the PDF itself.
    final start = (index - 240).clamp(0, text.length);
    final end = (index + selectedText.length + 240).clamp(0, text.length);
    return text.substring(start, end).trim();
  }

  List<Rect> _activeWordRectsForPage(PdfPage page, Size scaledPageSize) {
    final startOffset = widget.activeTextOffset;
    if (startOffset == null) return const [];
    final activePage = _pageForOffset(startOffset);
    if (activePage != page.pageNumber) return const [];

    final pageText = _pageTextCache[page.pageNumber];
    if (pageText == null) {
      _ensurePageTextLoaded(page);
      return const [];
    }
    if (pageText.charRects.isEmpty) return const [];

    final pageIndex = page.pageNumber - 1;
    if (pageIndex < 0 || pageIndex >= widget.pageOffsets.length) {
      return const [];
    }
    final pageOffset = widget.pageOffsets[pageIndex];
    final pageTextStartInChapter = (pageIndex == 0 || pageOffset == 0)
        ? pageOffset
        : pageOffset + 2;

    final rawFullText = pageText.fullText;
    final trimmed = rawFullText.trim();
    final leadingTrimmed = trimmed.isEmpty ? 0 : rawFullText.indexOf(trimmed);

    final endOffset = widget.activeTextEnd ?? (startOffset + 1);
    final localStart = (startOffset - pageTextStartInChapter + leadingTrimmed)
        .clamp(0, pageText.charRects.length);
    final localEnd = (endOffset - pageTextStartInChapter + leadingTrimmed)
        .clamp(0, pageText.charRects.length);
    if (localStart >= localEnd) return const [];

    final merged = <Rect>[];
    for (var i = localStart; i < localEnd; i++) {
      final charRect = pageText.charRects[i].toRect(
        page: page,
        scaledPageSize: scaledPageSize,
      );
      if (charRect.isEmpty) continue;
      if (merged.isNotEmpty) {
        final prev = merged.last;
        final sameLine =
            (charRect.top - prev.top).abs() <= prev.height * 0.6 &&
            (charRect.bottom - prev.bottom).abs() <= prev.height * 0.6;
        if (sameLine) {
          merged[merged.length - 1] = prev.expandToInclude(charRect);
          continue;
        }
      }
      merged.add(charRect);
    }
    return merged;
  }

  @override
  Widget build(BuildContext context) => PdfViewer.file(
    widget.path,
    controller: _controller,
    params: PdfViewerParams(
      layoutStrategy: const SequentialPagesLayout(margin: 8, spacing: 8),
      backgroundColor: const Color(0xFFF1F3F8),
      textSelectionParams: const PdfTextSelectionParams(
        enabled: true,
        enableSelectionHandles: true,
        showContextMenuAutomatically: true,
      ),
      customizeContextMenuItems: (params, items) {
        items.insert(
          0,
          ContextMenuButtonItem(
            label: 'ترجمة النص المحدد',
            onPressed: () async {
              final selectedText = await params.textSelectionDelegate
                  .getSelectedText();
              params.dismissContextMenu();
              final text = selectedText.trim();
              if (text.isNotEmpty && mounted) {
                final context = await _selectionContext(text);
                if (mounted) {
                  widget.onTranslateSelection(text, params.anchorA, context);
                }
              }
            },
          ),
        );
      },
      pageOverlaysBuilder: (context, pageRect, page) {
        _visiblePage = page;
        final rects = _activeWordRectsForPage(page, pageRect.size);
        if (rects.isEmpty) return const [];
        return [
          IgnorePointer(
            child: CustomPaint(
              size: pageRect.size,
              painter: _PdfWordHighlightPainter(
                rects: rects,
                color: widget.highlightColor,
              ),
            ),
          ),
        ];
      },
    ),
  );
}

class _PdfWordHighlightPainter extends CustomPainter {
  const _PdfWordHighlightPainter({required this.rects, required this.color});

  final List<Rect> rects;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final fillPaint = Paint()
      ..color = color.withValues(alpha: 0.42)
      ..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    for (final rect in rects) {
      final padded = Rect.fromLTRB(
        rect.left - 2,
        rect.top - 1.5,
        rect.right + 2,
        rect.bottom + 1.5,
      );
      final rrect = RRect.fromRectAndRadius(padded, const Radius.circular(4));
      canvas.drawRRect(rrect, fillPaint);
      canvas.drawRRect(rrect, borderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PdfWordHighlightPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.rects != rects;
}
