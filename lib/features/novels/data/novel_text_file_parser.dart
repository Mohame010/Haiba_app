typedef NovelTextFileEntry = ({String? subtitle, String text, String? summary});
typedef NovelTextFileContent = ({
  String? introduction,
  Map<int, NovelTextFileEntry> chapters,
});

/// Parses the plain-text format used by [Novel.novelTextFileUrl].
///
/// Accepted headings include `Chapter 1`, `Chapter1`, `CHAPTER 1`, and
/// markdown headings such as `## Chapter 1`. Text before the first heading is
/// ignored so a title/preamble in the uploaded file cannot become chapter 1.
class NovelTextFileParser {
  const NovelTextFileParser._();

  static final RegExp _heading = RegExp(
    r'^\s{0,3}(?:#+\s*)?chapter\s*(\d+)\s*(?::|[-.]|\s|$)(.*)$',
    caseSensitive: false,
  );

  static Map<int, String> parse(String source) {
    return parseEntries(
      source,
    ).map((number, entry) => MapEntry(number, entry.text));
  }

  /// Parses chapter headings along with any optional subtitle on the heading line.
  static Map<int, NovelTextFileEntry> parseEntries(String source) {
    return parseContent(source).chapters;
  }

  static NovelTextFileContent parseContent(String source) {
    final normalized = _normalizeLineEndings(source);
    final result = <int, NovelTextFileEntry>{};
    final introduction = StringBuffer();
    int? currentNumber;
    String? currentSubtitle;
    final buffer = StringBuffer();

    void flush() {
      final number = currentNumber;
      if (number == null) return;
      final extracted = _extractSummary(buffer.toString());
      final text = _formatParagraphs(extracted.$1);
      if (text.isNotEmpty) {
        result[number] = (
          subtitle: currentSubtitle,
          text: text,
          summary: extracted.$2,
        );
      }
      buffer.clear();
    }

    for (final line in normalized.split('\n')) {
      final match = _heading.firstMatch(line);
      if (match != null) {
        flush();
        currentNumber = int.tryParse(match.group(1)!);
        final rawSubtitle = match
            .group(2)
            ?.replaceFirst(RegExp(r'^[:.\-\s]+'), '')
            .trim();
        currentSubtitle = (rawSubtitle != null && rawSubtitle.isNotEmpty)
            ? rawSubtitle
            : null;
        continue;
      }
      if (currentNumber != null) {
        buffer.writeln(line);
      } else {
        introduction.writeln(line);
      }
    }
    flush();
    final intro = _extractIntroduction(introduction.toString());
    return (introduction: intro, chapters: result);
  }

  static final RegExp _introHeading = RegExp(
    r'^\s{0,3}(?:#+\s*)?(?:نبذة عن الرواية|نبذه عن الروايه|about the novel)\s*[:：-]?\s*(.*)$',
    caseSensitive: false,
  );
  static final RegExp _summaryHeading = RegExp(
    r'^\s*(?:summry|summary)\s*[:：]\s*(.*)$',
    caseSensitive: false,
  );

  static String? extractIntroduction(String source) =>
      _extractIntroduction(_normalizeLineEndings(source));

  static String withoutIntroduction(String source) {
    final lines = _normalizeLineEndings(source).split('\n');
    final index = lines.indexWhere((line) => _introHeading.hasMatch(line));
    return index < 0 ? source : lines.take(index).join('\n');
  }

  static String? _extractIntroduction(String source) {
    final lines = source.split('\n');
    final index = lines.indexWhere((line) => _introHeading.hasMatch(line));
    if (index < 0) return null;
    final match = _introHeading.firstMatch(lines[index])!;
    return _formatParagraphs(
      [match.group(1) ?? '', ...lines.skip(index + 1)].join('\n'),
    );
  }

  static (String, String?) _extractSummary(String source) {
    final lines = source.split('\n');
    final index = lines.indexWhere((line) => _summaryHeading.hasMatch(line));
    if (index < 0) return (source, null);
    final match = _summaryHeading.firstMatch(lines[index])!;
    final summaryLines = <String>[match.group(1) ?? ''];
    var end = index + 1;
    if (summaryLines.first.trim().isEmpty) {
      while (end < lines.length && lines[end].trim().isNotEmpty) {
        summaryLines.add(lines[end]);
        end++;
      }
    }
    final summary = _formatParagraphs(summaryLines.join('\n'));
    lines.removeRange(index, end);
    return (lines.join('\n'), summary.isEmpty ? null : summary);
  }

  /// Formats a plain-text novel that has no chapter headings into paragraphs.
  static String formatPlainText(String source) {
    return _formatParagraphs(_normalizeLineEndings(source));
  }

  static String _normalizeLineEndings(String source) {
    return source
        .replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
  }

  static String _formatParagraphs(String value) {
    final paragraphs = value
        .split(RegExp(r'\n\s*\n+'))
        .map(
          (paragraph) => paragraph.replaceAll(RegExp(r'\s*\n\s*'), ' ').trim(),
        )
        .where((paragraph) => paragraph.isNotEmpty)
        .toList(growable: false);
    return paragraphs.join('\n\n');
  }
}
