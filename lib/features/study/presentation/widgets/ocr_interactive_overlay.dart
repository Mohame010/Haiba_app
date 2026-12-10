import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/theme/app_colors.dart';
import '../../../lectures/presentation/widgets/pdf_viewer/pdf_word_translation_dialog.dart';
import '../../data/mlkit_ocr_service.dart';
import 'link_summary_dialog.dart';

/// Interactive overlay for OCR word boxes that supports:
/// - Single tap on a word -> [PdfWordTranslationDialog]
/// - Single tap on a detected URL -> [LinkSummaryDialog]
/// - Long-press drag (or drag in [selectionMode]) across multiple words ->
///   selects and translates the entire phrase/sentence at once.
class OcrInteractiveOverlay extends StatefulWidget {
  const OcrInteractiveOverlay({
    super.key,
    required this.words,
    required this.scaleX,
    required this.scaleY,
    required this.documentTitle,
    this.fillBackground = false,
    this.selectionMode = false,
    this.usePdfViewerGestures = false,
  });

  final List<OcrWordBox> words;
  final double scaleX;
  final double scaleY;
  final String documentTitle;
  final bool fillBackground;
  final bool selectionMode;
  final bool usePdfViewerGestures;

  @override
  State<OcrInteractiveOverlay> createState() => _OcrInteractiveOverlayState();
}

class _OcrInteractiveOverlayState extends State<OcrInteractiveOverlay> {
  Offset? _dragStart;
  Offset? _dragCurrent;
  Offset? _lastGlobalPos;
  late Map<int, String> _linkByIndex;

  @override
  void initState() {
    super.initState();
    _linkByIndex = _detectLinks(widget.words);
  }

  @override
  void didUpdateWidget(covariant OcrInteractiveOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.words != widget.words) {
      _linkByIndex = _detectLinks(widget.words);
    }
  }

  Map<int, String> _detectLinks(List<OcrWordBox> words) {
    final map = <int, String>{};
    for (var i = 0; i < words.length; i++) {
      final url = LinkSummaryDialog.extractFirstUrl(words[i].text);
      if (url != null) {
        map[i] = LinkSummaryDialog.normalizeUrl(url);
      }
    }
    return map;
  }

  Rect _scaledRect(OcrWordBox word) => Rect.fromLTWH(
    word.bounds.left * widget.scaleX,
    word.bounds.top * widget.scaleY,
    word.bounds.width * widget.scaleX,
    word.bounds.height * widget.scaleY,
  );

  int? _hitTestWord(Offset localPos) {
    for (var i = 0; i < widget.words.length; i++) {
      if (_scaledRect(widget.words[i]).inflate(3).contains(localPos)) {
        return i;
      }
    }
    return null;
  }

  Set<int> _selectedIndices() {
    if (_dragStart == null || _dragCurrent == null) return const {};
    final selRect = Rect.fromPoints(_dragStart!, _dragCurrent!).inflate(4);
    final hits = <int>{};
    for (var i = 0; i < widget.words.length; i++) {
      if (_scaledRect(widget.words[i]).overlaps(selRect)) {
        hits.add(i);
      }
    }
    return hits;
  }

  bool _handleWordTap(Offset localPosition, Offset globalPosition) {
    final idx = _hitTestWord(localPosition);
    if (idx == null) return false;
    final link = _linkByIndex[idx];
    if (link != null) {
      LinkSummaryDialog.show(context, url: link);
      return true;
    }
    PdfWordTranslationDialog.show(
      context,
      word: widget.words[idx].text,
      pdfTitle: widget.documentTitle,
      sentenceContext: _contextForWord(idx),
      anchor: globalPosition,
    );
    return true;
  }

  String _contextForWord(int index) {
    final words = [...widget.words]
      ..sort((a, b) {
        final y = a.bounds.center.dy.compareTo(b.bounds.center.dy);
        return y == 0 ? a.bounds.left.compareTo(b.bounds.left) : y;
      });
    final lines = <List<OcrWordBox>>[];
    for (final word in words) {
      final line = lines.isNotEmpty ? lines.last : null;
      if (line == null ||
          (word.bounds.center.dy - line.first.bounds.center.dy).abs() >
              word.bounds.height * .65) {
        lines.add([word]);
      } else {
        line.add(word);
      }
    }
    final lineIndex = lines.indexWhere(
      (line) => line.contains(widget.words[index]),
    );
    if (lineIndex < 0) return widget.words.map((word) => word.text).join(' ');
    final start = (lineIndex - 1).clamp(0, lines.length - 1);
    final end = (lineIndex + 1).clamp(0, lines.length - 1);
    return lines
        .sublist(start, end + 1)
        .map((line) => line.map((word) => word.text).join(' '))
        .join(' ')
        .trim();
  }

  void _startSelection(Offset localPos, Offset globalPos) {
    setState(() {
      _dragStart = localPos;
      _dragCurrent = localPos;
      _lastGlobalPos = globalPos;
    });
  }

  void _updateSelection(Offset localPos, Offset globalPos) {
    setState(() {
      _dragCurrent = localPos;
      _lastGlobalPos = globalPos;
    });
  }

  void _endSelection() {
    final indices = _selectedIndices();
    final anchor = _lastGlobalPos;
    setState(() {
      _dragStart = null;
      _dragCurrent = null;
      _lastGlobalPos = null;
    });
    if (indices.isEmpty) return;

    final selectedBoxes = indices.map((i) => widget.words[i]).toList()
      ..sort((a, b) {
        final avgHeight = (a.bounds.height + b.bounds.height) / 2;
        final dy = a.bounds.center.dy - b.bounds.center.dy;
        if (dy.abs() > avgHeight * 0.55) {
          return dy.compareTo(0);
        }
        return a.bounds.left.compareTo(b.bounds.left);
      });

    final phrase = selectedBoxes.map((w) => w.text.trim()).join(' ').trim();
    if (phrase.isEmpty) return;

    if (indices.length == 1) {
      final singleLink = _linkByIndex[indices.first];
      if (singleLink != null) {
        LinkSummaryDialog.show(context, url: singleLink);
        return;
      }
    }

    final urlInPhrase = LinkSummaryDialog.extractFirstUrl(phrase);
    if (urlInPhrase != null && phrase.split(RegExp(r'\s+')).length <= 2) {
      LinkSummaryDialog.show(context, url: urlInPhrase);
      return;
    }

    PdfWordTranslationDialog.show(
      context,
      word: phrase,
      pdfTitle: widget.documentTitle,
      sentenceContext: indices.isEmpty
          ? phrase
          : _contextForWord(indices.first),
      anchor: anchor,
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedIndices();
    final selectionRect = (_dragStart != null && _dragCurrent != null)
        ? Rect.fromPoints(_dragStart!, _dragCurrent!)
        : null;

    final content = RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.fillBackground)
            for (var i = 0; i < widget.words.length; i++)
              Positioned.fromRect(
                rect: _scaledRect(widget.words[i]),
                child: ColoredBox(
                  color: Colors.white.withValues(alpha: .72),
                  child: FittedBox(
                    fit: BoxFit.fill,
                    child: Text(widget.words[i].text),
                  ),
                ),
              ),
          CustomPaint(
            painter: _OcrSelectionPainter(
              words: widget.words,
              scaleX: widget.scaleX,
              scaleY: widget.scaleY,
              selected: selected,
              selectionRect: selectionRect,
            ),
            child: const SizedBox.expand(),
          ),
        ],
      ),
    );

    if (widget.usePdfViewerGestures && !widget.selectionMode) {
      return PdfOverlayInteractionRegion(
        onTap: (details) =>
            _handleWordTap(details.localPosition, details.globalPosition),
        child: content,
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapUp: (details) =>
          _handleWordTap(details.localPosition, details.globalPosition),
      onLongPressStart: (d) =>
          _startSelection(d.localPosition, d.globalPosition),
      onLongPressMoveUpdate: (d) =>
          _updateSelection(d.localPosition, d.globalPosition),
      onLongPressEnd: (_) => _endSelection(),
      onPanStart: widget.selectionMode
          ? (d) => _startSelection(d.localPosition, d.globalPosition)
          : null,
      onPanUpdate: widget.selectionMode
          ? (d) => _updateSelection(d.localPosition, d.globalPosition)
          : null,
      onPanEnd: widget.selectionMode ? (_) => _endSelection() : null,
      child: content,
    );
  }
}

/// The original PDF pixels stay visible. OCR boxes are hit targets only; a
/// single painter draws transient selection feedback instead of one widget per word.
class _OcrSelectionPainter extends CustomPainter {
  const _OcrSelectionPainter({
    required this.words,
    required this.scaleX,
    required this.scaleY,
    required this.selected,
    required this.selectionRect,
  });

  final List<OcrWordBox> words;
  final double scaleX;
  final double scaleY;
  final Set<int> selected;
  final Rect? selectionRect;

  @override
  void paint(Canvas canvas, Size size) {
    if (selected.isEmpty && selectionRect == null) return;
    final highlight = Paint()..color = AppColors.primary.withValues(alpha: .28);
    for (final index in selected) {
      final box = words[index].bounds;
      canvas.drawRect(
        Rect.fromLTWH(
          box.left * scaleX,
          box.top * scaleY,
          box.width * scaleX,
          box.height * scaleY,
        ),
        highlight,
      );
    }
    if (selectionRect case final rect?) {
      canvas.drawRect(
        rect,
        Paint()..color = AppColors.primary.withValues(alpha: .12),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OcrSelectionPainter oldDelegate) =>
      oldDelegate.words != words ||
      oldDelegate.scaleX != scaleX ||
      oldDelegate.scaleY != scaleY ||
      oldDelegate.selected != selected ||
      oldDelegate.selectionRect != selectionRect;
}
