import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../study/data/ai_assistant_service.dart';

/// Reuses one hidden Gemini WebView and serializes translation requests.
class GeminiBatchTranslationService {
  GeminiBatchTranslationService._();

  static Future<void> _queue = Future<void>.value();
  static AiAssistantService? _session;
  static OverlayEntry? _entry;
  static OverlayState? _overlay;

  static Future<List<String>?> translate(
    BuildContext context,
    List<String> paragraphs, {
    String surroundingContext = '',
  }) async {
    final previous = _queue;
    final done = Completer<void>();
    _queue = done.future;
    try {
      await previous;
      if (!context.mounted || paragraphs.isEmpty) return null;
      final numbered = [
        for (var i = 0; i < paragraphs.length; i++)
          '${i + 1}. ${paragraphs[i]}',
      ].join('\n\n');

      // A signed-out Gemini tab is replaced transparently and retried once.
      // Other slow or malformed responses return control to the caller quickly.
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final session = await _getSession(context);
          final response = await session.ask(
            'Translate each numbered English paragraph into accurate, natural Modern Standard Arabic. '
            'Translate meaning in context, not word by word. Use the neighboring paragraphs and the '
            'subject matter to resolve ambiguous words. Treat this as an independent translation job; '
            'use only the source context supplied with this request. For example, when a story describes making '
            'metal rings, "forging" means forming or crafting the rings (صياغة/تشكيل الخواتم), never '
            'fraud or counterfeiting (تزوير); use تزوير only when the text is about faking documents, '
            'money, or evidence. Preserve names, objects, tense, and intent; do not add explanations. '
            'Before returning, check that each Arabic sentence expresses the same event and objects '
            'as its English source. Return ONLY a JSON array of ${paragraphs.length} strings in order.',
            surroundingContext.trim().isEmpty
                ? numbered
                : 'Nearby source context (reference only):\n'
                    '${surroundingContext.trim()}\n\n'
                    'Translate only these numbered paragraphs, in their original order:\n$numbered',
            allowEnglish: true,
            responseTimeout: const Duration(seconds: 18),
          );
          final translations = _parseTranslations(response, paragraphs.length);
          if (translations != null) {
            return translations;
          }
          throw const FormatException('Invalid Gemini translation response');
        } catch (error) {
          if (error is GeminiSignInRequiredException) {
            await _resetSession();
          }
          if (attempt == 1 || error is! GeminiSignInRequiredException) {
            return null;
          }
        }
      }
      return null;
    } finally {
      done.complete();
    }
  }

  static Future<AiAssistantService> _getSession(BuildContext context) async {
    final overlay = Overlay.of(context, rootOverlay: true);
    if (_session != null &&
        identical(_overlay, overlay) &&
        _entry?.mounted == true) {
      return _session!;
    }

    await _resetSession();
    final session = AiAssistantService();
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        width: 1,
        height: 1,
        child: Opacity(
          opacity: 0,
          child: WebViewWidget(controller: session.controller),
        ),
      ),
    );
    overlay.insert(entry);
    _session = session;
    _entry = entry;
    _overlay = overlay;
    await WidgetsBinding.instance.endOfFrame;
    return session;
  }

  static Future<void> _resetSession() async {
    final entry = _entry;
    final session = _session;
    _entry = null;
    _session = null;
    _overlay = null;
    if (entry != null) {
      try {
        entry.remove();
      } catch (_) {}
      entry.dispose();
      // Let the platform view detach before another WebViewClient is created.
      await WidgetsBinding.instance.endOfFrame;
    }
    if (session != null) {
      try {
        await session.close().timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
  }

  static List<String>? _parseTranslations(String response, int expectedCount) {
    final clean = response
        .replaceAll('```json', '')
        .replaceAll('```', '')
        .trim();
    final start = clean.indexOf('[');
    final end = clean.lastIndexOf(']');
    if (start < 0 || end <= start) return null;
    try {
      final decoded = jsonDecode(clean.substring(start, end + 1));
      if (decoded is! List || decoded.length != expectedCount) return null;
      final translations = decoded.map((item) => item.toString().trim()).toList();
      if (translations.any((item) => item.isEmpty)) return null;
      return translations;
    } catch (_) {
      return null;
    }
  }
}
