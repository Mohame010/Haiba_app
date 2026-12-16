import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;


/// Translates missing novel chapter paragraphs contextually via free Google
/// Translate (with MyMemory fallback) into clear, simple Arabic (without
/// regional dialect) and caches results in memory + Hive disk storage.
class NovelParagraphTranslationService {
  static const _boxName = 'novel_paragraph_translations';
  static const _keyPrefix = 'ar_v3_';
  static const _cacheVersion = 'contextual_gemini_v2:';
  static const _maxChunkLength = 1600;

  static final NovelParagraphTranslationService instance =
      NovelParagraphTranslationService._();

  factory NovelParagraphTranslationService({http.Client? client}) {
    if (client == null) return instance;
    return NovelParagraphTranslationService._(client: client);
  }

  NovelParagraphTranslationService._({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, String> _memoryCache = {};
  final Map<String, Future<String>> _inFlight = {};
  Future<Box<String>?>? _boxFuture;
  bool _cacheHydrated = false;

  /// Stable, short MD5 cache key for an English paragraph.
  String keyForParagraph(String englishText) {
    final normalized = englishText.trim().replaceAll(RegExp(r'\s+'), ' ');
    final digest = md5
        .convert(utf8.encode('$_cacheVersion$normalized'))
        .toString();
    return '$_keyPrefix$digest';
  }

  /// Opens the Hive box once and hydrates the in-memory cache.
  Future<void> warmUp() async {
    if (_cacheHydrated) return;
    final box = await _openBoxSafe();
    if (box == null || _cacheHydrated) return;
    for (final key in box.keys) {
      if (key is String && key.startsWith(_keyPrefix)) {
        final value = box.get(key);
        if (value != null && value.isNotEmpty) {
          _memoryCache[key] = value;
        }
      }
    }
    _cacheHydrated = true;
  }

  /// Returns cached translation immediately if available in memory.
  String? getCachedSync(String englishText) {
    final clean = englishText.trim();
    if (clean.isEmpty) return null;
    final cached = _memoryCache[keyForParagraph(clean)];
    return (cached != null && cached.isNotEmpty) ? cached : null;
  }

  /// Translates [text] contextually to clear, simple Arabic and caches it.
  /// Returns an empty string if translation fails (never throws).
  Future<String> translate(String text) async {
    final source = text.trim();
    if (source.isEmpty) return '';

    final key = keyForParagraph(source);
    final memCached = _memoryCache[key];
    if (memCached != null && memCached.isNotEmpty) {
      return memCached;
    }

    await warmUp();
    final afterWarmUp = _memoryCache[key];
    if (afterWarmUp != null && afterWarmUp.isNotEmpty) {
      return afterWarmUp;
    }

    final existingFlight = _inFlight[key];
    if (existingFlight != null) {
      return existingFlight;
    }

    final future = _fetchAndCache(key, source);
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(key);
    }
  }

  Future<String> _fetchAndCache(String key, String source) async {
    final raw = await _translateWithChunking(source);
    if (raw.isEmpty) return '';

    final clean = toClearSimpleArabic(
      raw,
    );
    if (clean.isEmpty) return '';

    await cacheTranslation(source, clean);
    return clean;
  }

  Future<void> cacheTranslation(String source, String translated) async {
    final key = keyForParagraph(source);
    final clean = toClearSimpleArabic(translated);
    if (clean.isEmpty) return;
    _memoryCache[key] = clean;
    final box = await _openBoxSafe();
    if (box != null) {
      try {
        await box.put(key, clean);
      } catch (e) {
        debugPrint('[NovelParagraphTranslationService] Cache write error: $e');
      }
    }
  }

  Future<void> cacheTranslations(Map<String, String> translations) async {
    final values = <String, String>{};
    for (final entry in translations.entries) {
      final clean = toClearSimpleArabic(entry.value);
      if (clean.isNotEmpty) values[keyForParagraph(entry.key)] = clean;
    }
    _memoryCache.addAll(values);
    final box = await _openBoxSafe();
    if (box != null && values.isNotEmpty) {
      try {
        await box.putAll(values);
      } catch (error) {
        debugPrint('[NovelParagraphTranslationService] Cache write error: $error');
      }
    }
  }

  Future<Box<String>?> _openBoxSafe() {
    _boxFuture ??= () async {
      try {
        if (Hive.isBoxOpen(_boxName)) {
          return Hive.box<String>(_boxName);
        }
        return await Hive.openBox<String>(_boxName);
      } catch (e) {
        // Hive may be uninitialized in isolated widget tests.
        debugPrint('[NovelParagraphTranslationService] Hive unavailable: $e');
        return null;
      }
    }();
    return _boxFuture!;
  }

  Future<String> _translateWithChunking(String text) async {
    if (text.length <= _maxChunkLength) {
      return _translateChunkFree(text);
    }

    final sentences = text.split(RegExp(r'(?<=[.!?])\s+'));
    final chunks = <String>[];
    final current = StringBuffer();

    for (final sentence in sentences) {
      if (current.isNotEmpty &&
          current.length + 1 + sentence.length > _maxChunkLength) {
        chunks.add(current.toString().trim());
        current.clear();
      }
      if (current.isNotEmpty) current.write(' ');
      current.write(sentence);
    }
    if (current.isNotEmpty) {
      chunks.add(current.toString().trim());
    }

    final translatedParts = <String>[];
    for (var i = 0; i < chunks.length; i++) {
      final part = await _translateChunkFree(chunks[i]);
      if (part.isEmpty) return '';
      translatedParts.add(part);
      if (i + 1 < chunks.length) {
        await Future.delayed(const Duration(milliseconds: 60));
      }
    }
    return translatedParts.join(' ').trim();
  }

  /// Free-network fallback for a failed Gemini request. It deliberately skips
  /// persistent caching so the next visit can retry the contextual translation.
  Future<String> translateFallbackUncached(String text) async {
    final source = text.trim();
    if (source.isEmpty) return '';
    final raw = await _translateWithChunking(source);
    return toClearSimpleArabic(raw);
  }

  /// Free Google Translate (`gtx`) with MyMemory fallback.
  Future<String> _translateChunkFree(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return '';

    try {
      final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
        'client': 'gtx',
        'sl': 'en',
        'tl': 'ar',
        'dt': 't',
        'q': clean,
      });
      final res = await _client.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final dynamic data = jsonDecode(res.body);
        if (data is List && data.isNotEmpty && data[0] is List) {
          final buffer = StringBuffer();
          for (final part in (data[0] as List)) {
            if (part is List && part.isNotEmpty && part[0] != null) {
              buffer.write(part[0].toString());
            }
          }
          final result = buffer.toString().trim();
          if (result.isNotEmpty) return result;
        }
      }
    } catch (e) {
      debugPrint(
        '[NovelParagraphTranslationService] Google translate error: $e',
      );
    }

    try {
      final uri = Uri.https('api.mymemory.translated.net', '/get', {
        'q': clean,
        'langpair': 'en|ar',
      });
      final res = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final result = (data['responseData']?['translatedText'] ?? '')
            .toString()
            .trim();
        if (result.isNotEmpty) return result;
      }
    } catch (e) {
      debugPrint('[NovelParagraphTranslationService] MyMemory error: $e');
    }

    return '';
  }

  /// Normalizes spacing and punctuation for clear, simple standard Arabic
  /// without converting phrasing into regional dialect.
  static String toClearSimpleArabic(String arabic) {
    final trimmed = arabic.trim();
    if (trimmed.isEmpty) return '';
    return trimmed
        .replaceAll(RegExp(r' {2,}'), ' ')
        .replaceAll(RegExp(r'\s+([،؛؟.!])'), r'$1')
        .trim();
  }

  @visibleForTesting
  void clearMemoryCacheForTest() {
    _memoryCache.clear();
    _inFlight.clear();
    _cacheHydrated = false;
    _boxFuture = null;
  }
}
