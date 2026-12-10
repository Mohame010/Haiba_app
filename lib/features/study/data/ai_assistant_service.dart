import 'dart:async';
import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

import '../../novels/domain/novel_entities.dart';

/// One browser session for exactly one prompt and one Gemini web response.
class AiAssistantService {
  AiAssistantService() {
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!_loaded.isCompleted) _loaded.complete();
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && !_loaded.isCompleted) {
              _loaded.completeError(StateError('تعذر فتح Gemini'));
            }
          },
        ),
      )
      ..loadRequest(Uri.parse('https://gemini.google.com/app'));
  }

  late final WebViewController controller;
  final Completer<void> _loaded = Completer<void>();
  bool _closed = false;

  Future<void> close() async {
    _closed = true;
    try {
      await controller.loadRequest(Uri.parse('about:blank'));
    } catch (_) {
      // The platform view may already have been removed.
    }
  }

  Future<Map<String, dynamic>> _evaluate(String script) async {
    final raw = await controller.runJavaScriptReturningResult(script);
    final value = raw is String ? raw : raw.toString();
    final decoded = jsonDecode(value);
    if (decoded is String)
      return Map<String, dynamic>.from(jsonDecode(decoded) as Map);
    return Map<String, dynamic>.from(decoded as Map);
  }

  /// Validates user question input to reject weird symbols, scripts, or code.
  static String? validateStudyQuestion(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      return 'اكتب سؤالك أولًا.';
    }
    if (trimmed.length < 3) {
      return 'السؤال قصير جدًا، اكتب سؤالًا واضحًا.';
    }
    // Allow Arabic, English, numbers, spaces, and standard punctuation only.
    final allowed = RegExp(
      r'^[\u0600-\u06FFa-zA-Z0-9\s\?\؟\.\,\،\!\:\-\(\)\"\n]+$',
    );
    if (!allowed.hasMatch(trimmed)) {
      return 'غير مسموح بإدخال رموز أو شفرات غريبة في السؤال.';
    }
    if (!RegExp(r'[\u0600-\u06FFa-zA-Z]{2,}').hasMatch(trimmed)) {
      return 'يجب أن يحتوي السؤال على كلمات واضحة.';
    }
    return null;
  }

  /// Checks whether a custom [question] has any relation to [pageText]
  /// (ignoring common Arabic/English stop words).
  static bool isQuestionRelatedToPages(String question, String pageText) {
    final qLower = question.toLowerCase();
    final studyKeywords = [
      'لخص',
      'لخّص',
      'ملخص',
      'نقاط',
      'اشرح',
      'امتحان',
      'اسئلة',
      'أسئلة',
      'اختبار',
      'صفحة',
      'الصفحة',
      'درس',
      'الدرس',
      'معنى',
      'ترجم',
      'summarize',
      'summary',
      'explain',
      'exam',
      'quiz',
      'points',
      'page',
    ];
    for (final kw in studyKeywords) {
      if (qLower.contains(kw)) return true;
    }

    final pageLower = pageText.toLowerCase();
    final tokens = qLower
        .split(RegExp(r'[\s\?\؟\.\,\،\!\:\-\(\)]+'))
        .where((t) => t.length >= 3)
        .toList();
    if (tokens.isEmpty) return true;

    const stopWords = {
      'ماهي',
      'ماهو',
      'ماذا',
      'كيف',
      'لماذا',
      'متى',
      'اين',
      'أين',
      'هل',
      'على',
      'في',
      'من',
      'إلى',
      'الى',
      'عن',
      'هذا',
      'هذه',
      'ذلك',
      'التي',
      'الذي',
      'what',
      'why',
      'how',
      'when',
      'where',
      'who',
      'the',
      'and',
      'for',
      'with',
      'this',
      'that',
      'from',
    };
    final meaningful = tokens.where((t) => !stopWords.contains(t)).toList();
    if (meaningful.isEmpty) return true;

    for (final token in meaningful) {
      if (pageLower.contains(token)) return true;
    }
    return false;
  }

  Future<String> ask(
    String question,
    String pageText, {
    bool allowEnglish = false,
    Duration responseTimeout = const Duration(seconds: 45),
  }) async {
    final cleaned = pageText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) throw StateError('لا يوجد نص واضح في هذه الصفحة.');
    final context = cleaned.length > 12000
        ? cleaned.substring(0, 12000)
        : cleaned;
    final prompt = allowEnglish
        ? 'Follow the exact format requested below based ONLY on the provided study pages. '
            'Do NOT include any intro like "Gemini said" or "قال جيمناي".\n'
            'Study pages:\n$context\nRequest: ${question.trim()}'
        : 'أجب باللهجة المصرية البسيطة والواضحة وبشكل احترافي ومباشر اعتمادًا على نص الصفحات الدراسية التالية فقط، '
            'دون كتابة أي مقدمات مثل "قال جيمناي" أو "يقول جيمناي"، ودون استخدام رموز تنسيق مثل النجوم أو الهاشتاج. '
            'إذا كان السؤال خارج نطاق النص أو لا يتعلق بالدراسة المرفقة، أجب فقط بـ: '
            '"عذرًا، هذا السؤال غير مرتبط بمحتوى الصفحات الدراسية المرفقة."\n'
            'نص الصفحات:\n$context\nالسؤال: ${question.trim()}';
    await _loaded.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () => throw StateError('انتهت مهلة فتح Gemini'),
    );
    final deadline = DateTime.now().add(const Duration(seconds: 25));
    Map<String, dynamic>? sent;
    while (DateTime.now().isBefore(deadline)) {
      if (_closed) throw StateError('أُغلقت جلسة Gemini');
      sent = await _evaluate('''(() => {
        const input = document.querySelector('[contenteditable="true"][role="textbox"]')
          || document.querySelector('[contenteditable="true"]');
        if (!input) return JSON.stringify({status: 'waiting'});
        const before = document.querySelectorAll('model-response').length;
        input.focus();
        input.textContent = ${jsonEncode(prompt)};
        input.dispatchEvent(new InputEvent('input', {bubbles: true, inputType: 'insertText', data: ${jsonEncode(prompt)}}));
        const send = document.querySelector('button[aria-label*="Send"], button[aria-label*="إرسال"], button[data-test-id="send-button"]');
        if (!send || send.disabled) return JSON.stringify({status: 'waiting'});
        send.click();
        return JSON.stringify({status: 'sent', before});
      })()''');
      if (sent['status'] == 'sent') break;
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    if (sent?['status'] != 'sent') {
      throw StateError(
        'تعذر إرسال السؤال إلى Gemini. تأكد من اتصالك بالإنترنت وحاول مرة أخرى.',
      );
    }
    final before = (sent!['before'] as num).toInt();
    final responseDeadline = DateTime.now().add(responseTimeout);
    String last = '';
    var stable = 0;
    while (DateTime.now().isBefore(responseDeadline)) {
      if (_closed) throw StateError('أُغلقت جلسة Gemini');
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final result = await _evaluate('''(() => {
        const replies = document.querySelectorAll('model-response');
        const node = replies.length > $before ? replies[replies.length - 1] : null;
        return JSON.stringify({answer: node?.innerText?.trim() || ''});
      })()''');
      final answer = result['answer']?.toString().trim() ?? '';
      if (answer.isNotEmpty && answer == last) {
        stable++;
        if (stable >= 3) return _sanitizeAnswer(answer);
      } else {
        stable = 0;
        last = answer;
      }
    }
    throw StateError('لم يصل رد من المساعد الذكي في الوقت المحدد.');
  }

  /// Parses a JSON array returned by Gemini into [NovelChapterQuestion] items.
  static List<NovelChapterQuestion> parseQuizQuestions(
    String raw, {
    required String chapterId,
  }) {
    final cleaned = _sanitizeAnswer(
      raw,
    ).replaceAll('```json', '').replaceAll('```', '').trim();
    final start = cleaned.indexOf('[');
    final end = cleaned.lastIndexOf(']');
    if (start == -1 || end <= start) {
      throw const FormatException('لم يُرجع المساعد صيغة أسئلة صالحة.');
    }
    final jsonSlice = cleaned.substring(start, end + 1);
    final decoded = jsonDecode(jsonSlice);
    if (decoded is! List) {
      throw const FormatException('صيغة الأسئلة غير صالحة.');
    }
    final questions = <NovelChapterQuestion>[];
    for (var i = 0; i < decoded.length; i++) {
      final item = decoded[i];
      if (item is! Map) continue;
      final qText = item['question']?.toString().trim() ?? '';
      final rawOpts = item['options'];
      if (qText.isEmpty || rawOpts is! List || rawOpts.length < 2) continue;
      final opts = rawOpts
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (opts.length < 2) continue;
      final rawIdx = item['correctIndex'];
      final idx =
          (rawIdx is num
                  ? rawIdx.toInt()
                  : int.tryParse(rawIdx?.toString() ?? '') ?? 0)
              .clamp(0, opts.length - 1);
      final exp = item['explanation']?.toString().trim() ?? '';
      questions.add(
        NovelChapterQuestion(
          id: '${chapterId}_q_${i + 1}',
          chapterId: chapterId,
          question: qText,
          options: opts,
          correctIndex: idx,
          explanation: exp,
          sortOrder: i,
        ),
      );
    }
    if (questions.isEmpty) {
      throw const FormatException('تعذر استخراج أسئلة من الرد.');
    }
    return questions;
  }

  /// Cleans model output from weird symbols, markdown artifacts, and UI prefixes.
  static String sanitizeModelOutput(String raw) {
    var cleaned = raw.trim();
    final prefixPatterns = [
      RegExp(
        r'^(قال|يقول|رد|أجاب)\s*(جيمناي|gemini|هيبة)\s*[:：\-]?\s*',
        caseSensitive: false,
        multiLine: true,
      ),
      RegExp(r'^قول\s+هيبة\s+رايه\s+إن\s*[:：\-]?\s*', multiLine: true),
      RegExp(
        r'^(gemini|جيمناي)\s*(said|يقول|قال)?\s*[:：\-]?\s*',
        caseSensitive: false,
        multiLine: true,
      ),
    ];
    for (final pattern in prefixPatterns) {
      cleaned = cleaned.replaceAll(pattern, '');
    }

    // Remove invisible/control characters and stray HTML tags.
    cleaned = cleaned.replaceAll(
      RegExp(r'[\u200B-\u200D\uFEFF\u0000-\u0008\u000B\u000C\u000E-\u001F]'),
      '',
    );
    cleaned = cleaned.replaceAll(RegExp(r'<[^>]*>'), '');

    // Remove markdown headings, bold/italic markers, code fences, and divider runs.
    cleaned = cleaned.replaceAll(RegExp(r'```[a-zA-Z]*'), '');
    cleaned = cleaned.replaceAll('```', '');
    cleaned = cleaned.replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '');
    cleaned = cleaned.replaceAll(RegExp(r'\*\*|\*|__|~~|`'), '');
    cleaned = cleaned.replaceAll(
      RegExp(r'^\s*[-=_~]{3,}\s*$', multiLine: true),
      '',
    );

    // Normalize bullet points and excessive blank lines.
    cleaned = cleaned.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return cleaned.trim();
  }

  static String _sanitizeAnswer(String raw) => sanitizeModelOutput(raw);
}
