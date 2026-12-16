import 'package:pdfrx/pdfrx.dart';

import '../../lectures/presentation/widgets/pdf_viewer/pdf_document_store.dart';

class NovelPdfText {
  const NovelPdfText({
    required this.localPath,
    required this.text,
    required this.pageOffsets,
  });

  final String localPath;
  final String text;
  final List<int> pageOffsets;
}

/// Cleans PDF text by removing common artifacts like page numbers,
/// headers, footers, and standalone title lines.
String _cleanPdfPageText(String text, String title) {
  if (text.isEmpty) return '';

  final lines = text.split('\n');
  final cleaned = <String>[];
  final titleKey = _pdfHeaderKey(title);
  final nonEmptyIndexes = [
    for (var index = 0; index < lines.length; index++)
      if (lines[index].trim().isNotEmpty) index,
  ];
  final lastNonEmptyIndex = nonEmptyIndexes.isEmpty ? -1 : nonEmptyIndexes.last;
  final firstLines = nonEmptyIndexes.take(2).toSet();
  final firstTwoLinesKey = firstLines
      .map((index) => _pdfHeaderKey(lines[index]))
      .join();
  final isTitleSplitAcrossHeader =
      titleKey.isNotEmpty && firstTwoLinesKey == titleKey;

  for (var index = 0; index < lines.length; index++) {
    final line = lines[index];
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      cleaned.add('');
      continue;
    }

    // Skip common header/footer patterns
    if (RegExp(r'^(page|p\.)\s*\d+', caseSensitive: false).hasMatch(trimmed))
      continue;
    if (RegExp(r'^\d+\s*(of|/)\s*\d+', caseSensitive: false).hasMatch(trimmed))
      continue;

    // A page number belongs to the footer; preserve numbers in the body.
    if (index == lastNonEmptyIndex &&
        RegExp(r'^[\d\s.\-]+$').hasMatch(trimmed)) {
      continue;
    }

    // Remove the repeated novel title, including a title split over the first
    // two extracted header lines, while preserving the page's opening prose.
    final lineKey = _pdfHeaderKey(trimmed);
    if (titleKey.isNotEmpty &&
        (lineKey == titleKey ||
            (isTitleSplitAcrossHeader && firstLines.contains(index)) ||
            (firstLines.contains(index) &&
                lineKey.length >= 3 &&
                titleKey.startsWith(lineKey)))) {
      continue;
    }

    cleaned.add(line);
  }

  // Join and collapse multiple blank lines
  return cleaned.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

String _pdfHeaderKey(String value) => value.toLowerCase().replaceAll(
  RegExp(r'[\s\p{P}\p{S}]', unicode: true),
  '',
);

class NovelPdfTextService {
  const NovelPdfTextService();

  Future<NovelPdfText> load(String url, String title) async {
    final prepared = await const PdfDocumentStore().prepare(
      url: url,
      title: title,
    );
    final document = await PdfDocument.openFile(prepared.pdfPath);
    try {
      final buffer = StringBuffer();
      final offsets = <int>[];
      var length = 0;
      for (final page in document.pages) {
        offsets.add(length);
        final text = (await page.loadText())?.fullText.trim() ?? '';
        // Give the reader a frame between native text extraction calls on
        // large books so scrolling and playback controls remain responsive.
        await Future<void>.delayed(Duration.zero);
        if (text.isEmpty) continue;

        // Clean page text to remove page numbers, headers, footers
        final cleaned = _cleanPdfPageText(text, title);
        if (cleaned.isEmpty) continue;

        if (length > 0) {
          buffer.write('\n\n');
          length += 2;
        }
        buffer.write(cleaned);
        length += cleaned.length;
      }
      return NovelPdfText(
        localPath: prepared.pdfPath,
        text: buffer.toString(),
        pageOffsets: offsets,
      );
    } finally {
      await document.dispose();
    }
  }
}
