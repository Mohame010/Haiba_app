import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Local cache for the contextual explanation shown in word cards.
///
/// The key includes the context because the same word can have a different
/// meaning in another sentence. The in-memory in-flight map also deduplicates
/// simultaneous requests for the same word/context pair.
class WordReasonCacheService {
  WordReasonCacheService._();

  static final WordReasonCacheService instance = WordReasonCacheService._();

  static const _fileName = 'word_reason_answers_v1.json';
  static const _promptVersion = 'v2';
  final Map<String, String> _memory = {};
  final Map<String, Future<String?>> _inFlight = {};
  Map<String, dynamic>? _diskData;
  Future<void>? _loadFuture;

  String key({
    required String word,
    required String sentence,
    String? preloadedMeaning,
  }) => jsonEncode([
    _promptVersion,
    word.trim().toLowerCase(),
    sentence.trim().toLowerCase(),
  ]);

  Future<String?> get(String cacheKey) async {
    final memoryValue = _memory[cacheKey];
    if (memoryValue != null) return memoryValue;

    await _ensureLoaded();
    final value = _diskData?[cacheKey]?.toString().trim() ?? '';
    if (value.isEmpty) return null;
    _memory[cacheKey] = value;
    return value;
  }

  Future<String?> getOrLoad(
    String cacheKey,
    Future<String?> Function() loader,
  ) async {
    final cached = await get(cacheKey);
    if (cached != null) return cached;

    final existing = _inFlight[cacheKey];
    if (existing != null) return existing;

    final future = () async {
      final value = (await loader())?.trim() ?? '';
      if (value.isNotEmpty) await put(cacheKey, value);
      return value.isEmpty ? null : value;
    }();
    _inFlight[cacheKey] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(cacheKey);
    }
  }

  Future<void> put(String cacheKey, String value) async {
    final clean = value.trim();
    if (clean.isEmpty) return;
    _memory[cacheKey] = clean;
    await _ensureLoaded();
    (_diskData ??= {})[cacheKey] = clean;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$_fileName');
      await file.writeAsString(jsonEncode(_diskData), flush: true);
    } catch (_) {
      // Memory caching still protects the current session if disk access fails.
    }
  }

  Future<void> _ensureLoaded() {
    return _loadFuture ??= _loadFromDisk();
  }

  Future<void> _loadFromDisk() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$_fileName');
      if (!await file.exists()) {
        _diskData = {};
        return;
      }
      final decoded = jsonDecode(await file.readAsString());
      _diskData = decoded is Map
          ? decoded.map((key, value) => MapEntry(key.toString(), value))
          : <String, dynamic>{};
    } catch (_) {
      _diskData = {};
    }
  }
}
