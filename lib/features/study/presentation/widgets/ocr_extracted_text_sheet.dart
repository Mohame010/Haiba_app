import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../lectures/presentation/widgets/pdf_viewer/pdf_word_translation_dialog.dart';
import '../screens/quick_word_lookup_screen.dart';
import 'link_summary_dialog.dart';

/// Interactive bottom sheet showing OCR-extracted text.
/// Supports:
/// - Single-tap on a word for instant translation + contextual reason
/// - Long-press / drag selection of multiple words or full sentences to translate at once
/// - Automatic URL detection with content summary + open-in-browser prompt
class OcrExtractedTextSheet extends StatefulWidget {
  const OcrExtractedTextSheet({
    super.key,
    required this.title,
    required this.extractedText,
  });

  final String title;
  final String extractedText;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String extractedText,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          OcrExtractedTextSheet(title: title, extractedText: extractedText),
    );
  }

  @override
  State<OcrExtractedTextSheet> createState() => _OcrExtractedTextSheetState();
}

class _OcrExtractedTextSheetState extends State<OcrExtractedTextSheet> {
  final List<TapGestureRecognizer> _recognizers = [];
  String _selectedText = '';

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  List<InlineSpan> _buildSpans(String text) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();

    final spans = <InlineSpan>[];
    final tokenRegex = RegExp(
      r'''((?:https?:\/\/|www\.)[^\s\)\]\}\>"',]+|[A-Za-z0-9\u0600-\u06FF'-]+)''',
      caseSensitive: false,
    );

    var cursor = 0;
    for (final match in tokenRegex.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final token = match.group(0)!;
      final url = LinkSummaryDialog.extractFirstUrl(token);
      final recognizer = TapGestureRecognizer()
        ..onTap = () {
          if (url != null) {
            LinkSummaryDialog.show(context, url: url);
          } else {
            PdfWordTranslationDialog.show(
              context,
              word: token,
              pdfTitle: widget.title,
              sentenceContext: widget.extractedText,
            );
          }
        };
      _recognizers.add(recognizer);

      spans.add(
        TextSpan(
          text: token,
          recognizer: recognizer,
          style: url != null
              ? const TextStyle(
                  color: Color(0xFF2563EB),
                  decoration: TextDecoration.underline,
                  decorationColor: Color(0xFF2563EB),
                  fontWeight: FontWeight.w600,
                )
              : null,
        ),
      );
      cursor = match.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return spans;
  }

  void _translateSelection() {
    final sel = _selectedText.trim();
    if (sel.isEmpty) return;
    final url = LinkSummaryDialog.extractFirstUrl(sel);
    if (url != null && sel.split(RegExp(r'\s+')).length <= 2) {
      LinkSummaryDialog.show(context, url: url);
      return;
    }
    PdfWordTranslationDialog.show(
      context,
      word: sel,
      pdfTitle: widget.title,
      sentenceContext: widget.extractedText,
    );
  }

  @override
  Widget build(BuildContext context) {
    final clean = widget.extractedText.trim();

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.82,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(
                color: Colors.black12,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.document_scanner_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const Text(
                          'اضغط على كلمة للترجمة، أو حدّد جملة كاملة لترجمتها',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 11.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'ترجمة النص كاملًا',
                    onPressed: clean.isEmpty
                        ? null
                        : () {
                            Navigator.pop(context);
                            QuickWordLookupScreen.showCompact(
                              context,
                              initialText: clean,
                            );
                          },
                    icon: const Icon(
                      Icons.translate_rounded,
                      color: AppColors.primary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'نسخ النص',
                    onPressed: clean.isEmpty
                        ? null
                        : () async {
                            await Clipboard.setData(ClipboardData(text: clean));
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('تم نسخ النص المستخرج'),
                                ),
                              );
                            }
                          },
                    icon: const Icon(
                      Icons.copy_rounded,
                      color: Color(0xFF475569),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (clean.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'لم يتم العثور على نص واضح في هذه الصفحة/الصورة.',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 14,
                    color: Color(0xFF64748B),
                  ),
                  textAlign: TextAlign.center,
                ),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: SelectableText.rich(
                      TextSpan(
                        style: const TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 15,
                          height: 1.65,
                          color: Color(0xFF1E293B),
                        ),
                        children: _buildSpans(clean),
                      ),
                      onSelectionChanged: (selection, cause) {
                        final next = selection.isValid && !selection.isCollapsed
                            ? selection.textInside(clean).trim()
                            : '';
                        if (next != _selectedText) {
                          setState(() => _selectedText = next);
                        }
                      },
                      contextMenuBuilder: (ctx, editableTextState) {
                        final items = editableTextState.contextMenuButtonItems
                            .toList();
                        if (_selectedText.isNotEmpty) {
                          items.insert(
                            0,
                            ContextMenuButtonItem(
                              label: 'ترجمة المحدد',
                              onPressed: () {
                                editableTextState.hideToolbar();
                                _translateSelection();
                              },
                            ),
                          );
                        }
                        return AdaptiveTextSelectionToolbar.buttonItems(
                          anchors: editableTextState.contextMenuAnchors,
                          buttonItems: items,
                        );
                      },
                    ),
                  ),
                ),
              ),
            if (_selectedText.isNotEmpty)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                decoration: const BoxDecoration(
                  color: Color(0xFFF8FAFC),
                  border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _selectedText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12,
                          color: Color(0xFF475569),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: _translateSelection,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.translate_rounded, size: 16),
                      label: const Text(
                        'ترجمة المحدد',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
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
