import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../novels/domain/novel_entities.dart';

class GeminiSignInRequiredException implements Exception {
  const GeminiSignInRequiredException(this.message);
  final String message;
}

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
            debugPrint(
              '[AiAssistantService] WebResourceError: '
              'code=${error.errorCode}, desc=${error.description}, '
              'isMainFrame=${error.isForMainFrame}, url=${error.url}',
            );
            if (error.isForMainFrame == true && !_loaded.isCompleted) {
              _loadError = StateError(
                'تعذر فتح Gemini (${error.description})',
              );
              _loaded.complete();
            }
          },
        ),
      )
      ..loadRequest(Uri.parse('https://gemini.google.com/app'));
  }

  late final WebViewController controller;
  final Completer<void> _loaded = Completer<void>();
  Object? _loadError;
  bool _closed = false;

  Future<void> close() async {
    _closed = true;
    try {
      await controller.loadRequest(Uri.parse('about:blank'));
    } catch (_) {
      // Releasing the page is best effort; the service is already closed.
    }
  }

  Future<Map<String, dynamic>> _evaluate(String script) async {
    try {
      final raw = await controller.runJavaScriptReturningResult(script);
      if (raw is Map) return Map<String, dynamic>.from(raw);
      final value = (raw is String ? raw : raw.toString()).trim();
      if (value.isEmpty || value == 'null' || value == 'undefined') {
        return const <String, dynamic>{};
      }
      final decoded = jsonDecode(value);
      if (decoded is String) {
        final inner = jsonDecode(decoded);
        if (inner is Map) return Map<String, dynamic>.from(inner);
        return const <String, dynamic>{};
      }
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      return const <String, dynamic>{};
    } catch (e, st) {
      debugPrint('[AiAssistantService] JS evaluate error: $e\n$st');
      return const <String, dynamic>{};
    }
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
    bool startNewChat = false,
    Duration responseTimeout = const Duration(seconds: 45),
  }) async {
    // Preserve newlines so conversation history & page markers remain structured.
    final cleaned = pageText
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    if (cleaned.isEmpty) {
      debugPrint('[AiAssistantService] Empty pageText passed to ask().');
      throw StateError('لا يوجد نص واضح في هذه الصفحة.');
    }
    final context = cleaned.length > 14000
        ? cleaned.substring(0, 14000)
        : cleaned;
    final prompt = allowEnglish
        ? 'Follow the exact format requested below based ONLY on the provided study pages. '
              'Do NOT include any intro like "Gemini said" or "قال جيمناي". '
              'Do not mention accounts, Google sign-in, chat history, the website, '
              'or how this assistant works. Return only the requested study content.\n'
              'Study pages:\n$context\nRequest: ${question.trim()}'
        : 'أجب باللهجة المصرية البسيطة والواضحة وبشكل احترافي ومباشر اعتمادًا على نص الصفحات الدراسية وسجل المحادثة المرفق، '
              'دون كتابة أي مقدمات مثل "قال جيمناي" أو "يقول جيمناي"، ودون استخدام رموز تنسيق مثل النجوم أو الهاشتاج. '
              'لا تذكر تسجيل الدخول أو حساب جوجل أو استرجاع المحادثة أو طريقة عمل الموقع أو المساعد. '
              'اكتب الإجابة التعليمية المطلوبة فقط. '
              'إذا كان السؤال خارج نطاق النص أو لا يتعلق بالدراسة المرفقة، أجب فقط بـ: '
              '"عذرًا، هذا السؤال غير مرتبط بمحتوى الصفحات الدراسية المرفقة."\n'
              '$context\nالسؤال الحالي: ${question.trim()}';
    await _loaded.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        debugPrint('[AiAssistantService] Gemini page load timed out after 20s');
        throw TimeoutException('Gemini page load timed out');
      },
    );
    if (_loadError != null) {
      debugPrint('[AiAssistantService] Load error: $_loadError');
      throw _loadError!;
    }
    if (startNewChat) {
      // A new WebView can still restore the previous Gemini conversation from
      // shared browser storage. Check if we're already on a clean /app chat;
      // otherwise click New Chat or navigate to /app.
      final chat = await _evaluate('''(() => {
        const hasResponses = document.querySelectorAll('model-response').length > 0;
        const path = window.location.pathname || '';
        const isCleanApp = (path === '/app' || path === '/app/') && !hasResponses;
        if (isCleanApp) {
          return JSON.stringify({status: 'already_new'});
        }
        const action =
          document.querySelector('button[data-test-id*="new-chat"], a[data-test-id*="new-chat"]') ||
          [...document.querySelectorAll('button, a')].find((node) => {
            const label = (node.getAttribute('aria-label') || node.innerText || '').trim();
            const normalized = label.toLowerCase();
            return normalized.includes('new chat') || label.includes('محادثة جديدة') ||
                label.includes('دردشة جديدة');
          }) ||
          document.querySelector('a[href="/app"]');
        if (action) {
          action.click();
          return JSON.stringify({status: 'started'});
        }
        window.location.assign('https://gemini.google.com/app');
        return JSON.stringify({status: 'navigated'});
      })()''');
      debugPrint('[AiAssistantService] startNewChat status: ${chat['status']}');
      if (chat['status'] == 'started' || chat['status'] == 'navigated') {
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
    }
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    Map<String, dynamic>? sent;
    while (DateTime.now().isBefore(deadline)) {
      if (_closed) throw StateError('أُغلقت جلسة Gemini');
      sent = await _evaluate('''(() => {
        const input = document.querySelector('[contenteditable="true"][role="textbox"]')
          || document.querySelector('rich-textarea [contenteditable="true"]')
          || document.querySelector('div[contenteditable="true"][aria-label]')
          || document.querySelector('[contenteditable="true"]');
        if (!input) {
          const signInLink = document.querySelector('a[href*="accounts.google.com"], a[href*="ServiceLogin"]');
          const bodyText = document.body?.innerText?.toLowerCase() || '';
          if (signInLink || bodyText.includes('sign in to continue') ||
              bodyText.includes('تسجيل الدخول للمتابعة')) {
            return JSON.stringify({status: 'auth_required'});
          }
          return JSON.stringify({status: 'waiting_input'});
        }
        const before = document.querySelectorAll('model-response').length;
        const currentText = (input.innerText || input.textContent || '').trim();
        if (currentText.length === 0 || input.dataset.agyInjected !== '1') {
          input.focus();
          const setter = Object.getOwnPropertyDescriptor(
            window.HTMLElement.prototype, 'innerText')?.set;
          if (setter) setter.call(input, ${jsonEncode(prompt)});
          else input.textContent = ${jsonEncode(prompt)};
          input.dataset.agyInjected = '1';
          input.dispatchEvent(new InputEvent('input', {
            bubbles: true, inputType: 'insertText', data: ${jsonEncode(prompt)}
          }));
          input.dispatchEvent(new Event('input', {bubbles: true}));
          input.dispatchEvent(new Event('change', {bubbles: true}));
        }
        const send = document.querySelector(
          'button[data-test-id="send-button"], button[aria-label*="Send"], '
          + 'button[aria-label*="Submit"], button.send-button, '
          + 'button[aria-label*="إرسال"], button[aria-label*="إرسال الرسالة"]');
        const isDisabled = !send || send.disabled || send.getAttribute('aria-disabled') === 'true';
        if (isDisabled) return JSON.stringify({status: 'waiting_send'});
        send.click();
        return JSON.stringify({status: 'sent', before});
      })()''');
      if (sent['status'] == 'auth_required') {
        debugPrint('[AiAssistantService] Gemini auth_required detected.');
        throw const GeminiSignInRequiredException(
          'تعذر إكمال الطلب الآن. حاول مرة أخرى لاحقًا.',
        );
      }
      if (sent['status'] == 'sent') break;
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    if (sent?['status'] != 'sent') {
      debugPrint(
        '[AiAssistantService] Failed to send prompt. Last status: ${sent?['status']}, loadError: $_loadError',
      );
      if (_loadError != null) throw _loadError!;
      throw StateError(
        'تعذر إرسال السؤال إلى Gemini. تأكد من اتصالك بالإنترنت وحاول مرة أخرى.',
      );
    }
    final before = (sent!['before'] as num?)?.toInt() ?? 0;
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
        if (stable >= 2) return _sanitizeAnswer(answer);
      } else {
        stable = 0;
        last = answer;
      }
    }
    if (last.isNotEmpty) {
      debugPrint('[AiAssistantService] Response stabilized at deadline, returning partial/full answer.');
      return _sanitizeAnswer(last);
    }
    debugPrint('[AiAssistantService] Gemini response timed out with empty answer.');
    throw TimeoutException('Gemini response timed out');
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

    // The web response can contain account or chat-history advice unrelated
    // to the study question. Drop those sentences before showing the answer.
    final technicalAdvice = RegExp(
      r'حساب\s+(?:جوجل|google)|google account|تسجيل\s+الدخول|سجلت?\s+دخول|'
      r'sign[ -]?in|log[ -]?in|chat history|سجل\s+المحادثات?|تاريخ\s+المحادثات?|'
      r'(?:ترجع|الرجوع|تعود|العودة)\s+(?:إلى|لـ?|الى)?\s*(?:المحادثة|الدردشة)',
      caseSensitive: false,
    );
    cleaned = cleaned.replaceAllMapped(
      RegExp(r'[^.!؟\n]+[.!؟]?'),
      (match) =>
          technicalAdvice.hasMatch(match.group(0)!) ? '' : match.group(0)!,
    );
    cleaned = cleaned.replaceAll(RegExp(r'^[ \t]*\n', multiLine: true), '');

    // Normalize bullet points and excessive blank lines.
    cleaned = cleaned.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return cleaned.trim().isEmpty
        ? 'تعذر الحصول على إجابة مرتبطة بالمحتوى. حاول مرة أخرى.'
        : cleaned.trim();
  }

  static String _sanitizeAnswer(String raw) => sanitizeModelOutput(raw);
}
