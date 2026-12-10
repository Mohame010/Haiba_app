import 'dart:convert';

import 'package:hive_ce_flutter/hive_flutter.dart';

import '../domain/novel_entities.dart';
import '../domain/novel_word_normalizer.dart';

/// Account-scoped offline vocabulary storage.
///
/// Records are keyed by the authenticated account, so signing out never
/// exposes another account's saved words on the same device.
class VocabularyCacheService {
  VocabularyCacheService._();
  static final instance = VocabularyCacheService._();

  static const _boxName = 'account_vocabulary_cache_v1';
  Future<Box<dynamic>> _box() async {
    if (Hive.isBoxOpen(_boxName)) return Hive.box<dynamic>(_boxName);
    return Hive.openBox<dynamic>(_boxName);
  }

  String _key(String userId, String word) =>
      '$userId::${normalizeNovelWord(word)}';

  Future<void> save({
    required String userId,
    required String novelId,
    required NovelWord word,
    required String novelTitle,
    required int chapterNumber,
  }) async {
    final normalized = normalizeNovelWord(word.word);
    if (userId.trim().isEmpty || normalized.isEmpty) return;
    final box = await _box();
    final payload = <String, dynamic>{
      ...word.toMap(),
      'novel_id': novelId,
      'novel_title': novelTitle,
      'chapter_number': chapterNumber,
      'saved_at': DateTime.now().toUtc().toIso8601String(),
    };
    await box.put(_key(userId, normalized), jsonEncode(payload));
  }

  Future<List<NovelWord>> load({
    required String userId,
    String? novelId,
    int offset = 0,
    int limit = 30,
    String? queryText,
  }) async {
    final box = await _box();
    final query = queryText?.trim().toLowerCase() ?? '';
    final records = <Map<String, dynamic>>[];
    for (final key in box.keys) {
      if (key is! String || !key.startsWith('$userId::')) continue;
      final raw = box.get(key);
      if (raw is! String) continue;
      try {
        final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        if (novelId != null && map['novel_id']?.toString() != novelId) {
          continue;
        }
        if (query.isNotEmpty) {
          final haystack = '${map['word'] ?? ''} ${map['novel_title'] ?? ''}'
              .toLowerCase();
          if (!haystack.contains(query)) continue;
        }
        records.add(map);
      } catch (_) {}
    }
    records.sort(
      (a, b) => (b['saved_at']?.toString() ?? '').compareTo(
        a['saved_at']?.toString() ?? '',
      ),
    );
    return records
        .skip(offset)
        .take(limit)
        .map((map) => NovelWord.fromMap(map, ''))
        .toList(growable: false);
  }

  Future<int> count({required String userId, String? novelId}) async {
    final words = await load(userId: userId, novelId: novelId, limit: 100000);
    return words.length;
  }
}
