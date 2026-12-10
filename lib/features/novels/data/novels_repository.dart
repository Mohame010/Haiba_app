import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../domain/novel_entities.dart';
import '../domain/novel_word_normalizer.dart';
import 'free_dictionary_service.dart';
import 'vocabulary_cache_service.dart';
import 'novel_text_file_parser.dart';
import 'novel_pdf_text_service.dart';
import '../../core/helpers/app_logger.dart';
import '../../../core/services/payment_settings_service.dart';

typedef NovelWordDictionaryLoader =
    Future<Map<String, NovelWord>> Function(String novelId);
typedef ExternalNovelWordLookup = Future<WordResult> Function(String word);

class NovelsRepository {
  NovelsRepository({
    SupabaseClient? client,
    NovelWordDictionaryLoader? wordDictionaryLoader,
    ExternalNovelWordLookup? externalWordLookup,
  }) : this._(
         client: client,
         wordDictionaryLoader: wordDictionaryLoader,
         externalWordLookup: externalWordLookup,
       );

  NovelsRepository._({
    SupabaseClient? client,
    NovelWordDictionaryLoader? wordDictionaryLoader,
    ExternalNovelWordLookup? externalWordLookup,
  }) : _client = client ?? Supabase.instance.client,
       _wordDictionaryLoader = wordDictionaryLoader,
       _externalWordLookup = externalWordLookup ?? _lookupExternalWord;

  final SupabaseClient _client;
  final NovelWordDictionaryLoader? _wordDictionaryLoader;
  final ExternalNovelWordLookup _externalWordLookup;
  static const _wordCacheBox = 'novel_word_cache';
  static const _novelCacheBox = 'novel_content_cache';
  static const _quizCacheBox = 'novel_quiz_results';
  final Map<String, Future<Map<String, NovelWord>>> _wordDictionaries = {};

  String? get currentUserId => _client.auth.currentUser?.id;

  Future<({bool awarded, int pointsAwarded})> awardNovelProgressPoints({
    required String eventType,
    required String reference,
    Map<String, int>? answers,
  }) async {
    if (currentUserId == null) {
      throw StateError('سجّل الدخول للحصول على نقاط القراءة والاختبارات.');
    }
    final response = await _client.rpc(
      'award_novel_progress_points',
      params: {
        'p_event_type': eventType,
        'p_reference': reference,
        'p_answers': answers,
      },
    );
    final data = Map<String, dynamic>.from(response as Map);
    return (
      awarded: data['awarded'] == true,
      pointsAwarded: (data['points_awarded'] as num?)?.toInt() ?? 0,
    );
  }

  Future<List<Novel>> fetchNovels({
    String? level,
    int offset = 0,
    int limit = 10,
  }) async {
    final cacheKey = 'list_${level ?? 'all'}_${offset}_$limit';
    try {
      var matchingIds = <String>[];
      if (level != null && level.isNotEmpty) {
        final tokens = switch (level.toLowerCase()) {
          'beginner' => {'A1', 'A2', 'BEGINNER'},
          'intermediate' => {'B1', 'B2', 'INTERMEDIATE'},
          'advanced' => {'C1', 'C2', 'ADVANCED'},
          _ => {level.toUpperCase()},
        };
        final baseRows = await _client
            .from('novels')
            .select('id,level')
            .eq('is_published', true)
            .eq('category', 'novel');
        for (final row in baseRows.whereType<Map>()) {
          if (parseEditionTokens(row['level']).any(tokens.contains)) {
            matchingIds.add(row['id'].toString());
          }
        }
        try {
          final editionRows = await _client
              .from('novel_editions')
              .select('novel_id,level,levels');
          for (final row in editionRows.whereType<Map>()) {
            if (parseEditionTokens(
              row['level'],
              row['levels'],
            ).any(tokens.contains)) {
              matchingIds.add(row['novel_id'].toString());
            }
          }
        } catch (_) {
          // Older deployments may not have edition metadata yet.
        }
        matchingIds = matchingIds.toSet().toList(growable: false);
        if (matchingIds.isEmpty) return const [];
      }
      var query = _client
          .from('novels')
          .select('*, novel_chapters(id,title,sort_order)')
          .eq('is_published', true)
          .eq('category', 'novel');
      if (level != null && level.isNotEmpty)
        query = query.inFilter('id', matchingIds);
      final rows = await query
          .order('created_at', ascending: false)
          .range(offset, offset + limit - 1);
      final cachedRows = rows
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      if (cachedRows.isNotEmpty) {
        try {
          final ids = cachedRows.map((row) => row['id'].toString()).toList();
          final editionRows = await _client
              .from('novel_editions')
              .select('novel_id,level,levels')
              .inFilter('novel_id', ids);
          final labels = <String, Set<String>>{};
          for (final edition in editionRows.whereType<Map>()) {
            final id = edition['novel_id'].toString();
            labels
                .putIfAbsent(id, () => <String>{})
                .addAll(
                  parseEditionTokens(edition['level'], edition['levels']),
                );
          }
          for (final row in cachedRows) {
            final id = row['id'].toString();
            final levels = labels.putIfAbsent(id, () => <String>{});
            levels.addAll(parseEditionTokens(row['level']));
            row['_available_levels'] = levels.toList()
              ..sort((a, b) => _cefrRank(a).compareTo(_cefrRank(b)));
          }
        } catch (_) {
          // Base level still appears if edition metadata cannot be read.
          for (final row in cachedRows) {
            row['_available_levels'] = parseEditionTokens(row['level']);
          }
        }
      }
      await _writeNovelCache(cacheKey, jsonEncode(cachedRows));
      return cachedRows
          .map((row) => Novel.fromMap(Map<String, dynamic>.from(row)))
          .toList();
    } catch (_) {
      final cached = await _readNovelCache(cacheKey);
      if (cached is! String) rethrow;
      final rows = jsonDecode(cached);
      if (rows is! List) rethrow;
      return rows
          .whereType<Map>()
          .map((row) => Novel.fromMap(Map<String, dynamic>.from(row)))
          .toList();
    }
  }

  /// Books whose full chapter text was opened and saved on this device.
  /// The library listing alone is not enough to read a book offline.
  Future<List<Novel>> cachedReadableNovels({int limit = 6}) async {
    final box = await _openNovelCache();
    final novels = <Novel>[];
    final seenIds = <String>{};
    for (final key in box.keys) {
      if (key is! String || !key.startsWith('novel_')) continue;
      final raw = box.get(key);
      if (raw is! String) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) continue;
        final novel = Novel.fromMap(Map<String, dynamic>.from(decoded));
        if (!seenIds.contains(novel.id) &&
            novel.chapters.any((chapter) => chapter.text.trim().isNotEmpty)) {
          seenIds.add(novel.id);
          novels.add(novel);
          if (novels.length >= limit) break;
        }
      } catch (_) {
        // One damaged cache entry must not hide the other books.
      }
    }
    return novels;
  }

  static int _cefrRank(String level) => switch (level.trim().toUpperCase()) {
    'A1' || 'BEGINNER' => 1,
    'A2' => 2,
    'B1' || 'INTERMEDIATE' => 3,
    'B2' => 4,
    'C1' || 'ADVANCED' => 5,
    'C2' => 6,
    _ => 99,
  };

  /// Parses single or combined level strings like "B1", "B1-B2", "B1 to B2",
  /// "B1,B2", or a `levels` array into normalized CEFR tokens.
  static List<String> parseEditionTokens(
    dynamic rawLevel, [
    dynamic rawLevels,
  ]) {
    final tokens = <String>[];
    if (rawLevels is List) {
      for (final item in rawLevels) {
        final t = item?.toString().trim() ?? '';
        if (t.isNotEmpty) tokens.add(t.toUpperCase());
      }
    }
    final text = rawLevel?.toString().trim() ?? '';
    if (text.isNotEmpty) {
      final parts = text
          .split(RegExp(r'\s*(?:to|and|[-–—,/&+])\s*', caseSensitive: false))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty);
      tokens.addAll(parts.map((e) => e.toUpperCase()));
    }
    final unique = tokens.toSet().toList()
      ..sort((a, b) => _cefrRank(a).compareTo(_cefrRank(b)));
    return unique;
  }

  /// Formats one or more levels into a display label (e.g. `B1` or `B1 to B2`).
  static String formatEditionLabel(List<String> levels) {
    final unique =
        levels
            .map((e) => e.trim().toUpperCase())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
          ..sort((a, b) => _cefrRank(a).compareTo(_cefrRank(b)));
    if (unique.isEmpty) return '';
    if (unique.length == 1) return unique.first;
    return '${unique.first} to ${unique.last}';
  }

  Future<List<Map<String, dynamic>>> _queryEditionRows(String novelId) async {
    try {
      final rows = await _client
          .from('novel_editions')
          .select('level, levels, pdf_url, text_file_url, sort_order')
          .eq('novel_id', novelId)
          .order('sort_order');
      return rows
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      final rows = await _client
          .from('novel_editions')
          .select('level, pdf_url, text_file_url, sort_order')
          .eq('novel_id', novelId)
          .order('sort_order');
      return rows
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
  }

  Future<List<String>> fetchEditionLevels(String novelId) async {
    Map<String, dynamic>? base;
    List<Map<String, dynamic>> editions = const [];
    try {
      final row = await _client
          .from('novels')
          // Select the row's existing columns instead of naming optional text
          // URL columns that may not exist in older database schemas.
          .select('*, novel_chapters(id)')
          .eq('id', novelId)
          .maybeSingle();
      if (row != null) base = Map<String, dynamic>.from(row);
    } catch (_) {
      // Edition rows can still be shown if loading base metadata fails.
    }
    try {
      editions = await _queryEditionRows(novelId);
    } catch (_) {
      // Keep any base level available when edition metadata is unavailable.
    }

    try {
      // Group editions that point to the exact same PDF/text file so they appear
      // as a single combined widget (e.g. "B1 to B2").
      final groupedLabels = <String>[];
      final bySourceKey = <String, List<String>>{};
      final coveredTokens = <String>{};

      for (final row in editions) {
        final pdfUrl = row['pdf_url']?.toString().trim() ?? '';
        final textUrl = row['text_file_url']?.toString().trim() ?? '';
        final tokens = parseEditionTokens(row['level'], row['levels']);
        if (tokens.isEmpty) continue;
        coveredTokens.addAll(tokens);
        final sourceKey = '$pdfUrl|$textUrl';
        if (pdfUrl.isNotEmpty || textUrl.isNotEmpty) {
          bySourceKey.putIfAbsent(sourceKey, () => []).addAll(tokens);
        } else {
          groupedLabels.add(formatEditionLabel(tokens));
        }
      }

      for (final entry in bySourceKey.entries) {
        final label = formatEditionLabel(entry.value);
        if (label.isNotEmpty && !groupedLabels.contains(label)) {
          groupedLabels.add(label);
        }
      }

      final baseLevel = base?['level']?.toString().trim();
      final hasBaseChapters =
          (base?['novel_chapters'] as List?)?.isNotEmpty ?? false;
      final hasBaseText =
          (base?['novel_text_file_url'] ?? base?['text_file_url'])
              ?.toString()
              .trim()
              .isNotEmpty ??
          false;
      if (baseLevel != null &&
          baseLevel.isNotEmpty &&
          (hasBaseChapters || hasBaseText || editions.isEmpty) &&
          !coveredTokens.contains(baseLevel.toUpperCase())) {
        groupedLabels.insert(0, baseLevel);
      }

      return groupedLabels.toSet().toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<Novel?> fetchNovel(
    String novelId, {
    String? editionLevel,
    bool allowPaidContent = true,
  }) async {
    final cacheKey = editionLevel == null
        ? 'novel_$novelId'
        : 'novel_${novelId}_edition_$editionLevel';
    Map<String, dynamic>? row;
    try {
      final remote = await _client
          .from('novels')
          .select('*, novel_chapters(*), novel_characters(*)')
          .eq('id', novelId)
          .eq('is_published', true)
          .maybeSingle();
      if (remote == null) return null;
      if (remote['is_free'] != true && !allowPaidContent) {
        return Novel.fromMap(Map<String, dynamic>.from(remote));
      }
      final characterRelationships = await _client
          .from('novel_character_relationships')
          .select(
            'id, source_character_id, target_character_id, relationship_label, impact_summary, sort_order',
          )
          .eq('novel_id', novelId)
          .order('sort_order');
      List<dynamic> resources = const [];
      try {
        resources = await _client
            .from('novel_resources')
            .select(
              'id, title, description, resource_type, file_url, category, sort_order',
            )
            .eq('novel_id', novelId)
            .order('sort_order');
      } catch (_) {}
      List<dynamic> chapterQuestions = const [];
      try {
        chapterQuestions = await _client
            .from('novel_chapter_questions')
            .select(
              'id, chapter_id, question, options, correct_index, explanation, evidence_text, question_type, sort_order',
            )
            .eq('novel_id', novelId)
            .order('sort_order');
      } catch (_) {}
      final questionsByChapter = <String, List<Map<String, dynamic>>>{};
      for (final q in chapterQuestions.whereType<Map>()) {
        final qMap = Map<String, dynamic>.from(q);
        final cid = qMap['chapter_id']?.toString() ?? '';
        if (cid.isEmpty) continue;
        questionsByChapter.putIfAbsent(cid, () => []).add(qMap);
      }
      final rawChapters = (remote['novel_chapters'] as List? ?? const [])
          .whereType<Map>()
          .map((ch) {
            final chMap = Map<String, dynamic>.from(ch);
            final cid = chMap['id']?.toString() ?? '';
            final attached = questionsByChapter[cid];
            if (attached != null && attached.isNotEmpty) {
              chMap['novel_chapter_questions'] = attached;
            }
            return chMap;
          })
          .toList(growable: false);
      row = {
        ...Map<String, dynamic>.from(remote),
        'novel_chapters': rawChapters,
        'novel_character_relationships': characterRelationships,
        if (resources.isNotEmpty) 'novel_resources': resources,
      };
      final originalChapterCount = rawChapters.length;
      List<Map<String, dynamic>> editions = const [];
      try {
        editions = await _queryEditionRows(novelId);
      } catch (_) {}
      // Only match editions when an explicit editionLevel is provided.
      // When editionLevel is null, load the base novel with its text file/chapters.
      Map<String, dynamic>? edition;
      String? resolvedDisplayLevel;

      if (editionLevel != null && editionLevel.trim().isNotEmpty) {
        final targetLevel = editionLevel.trim();
        final targetTokens = parseEditionTokens(targetLevel);

        // The novel row is the canonical edition. Selecting its level must
        // keep the base text/chapters instead of resolving to a similarly
        // labelled row in novel_editions.
        final baseLevel = remote['level']?.toString().trim() ?? '';
        final hasBaseContent =
            rawChapters.isNotEmpty ||
            (remote['novel_text_file_url'] ?? remote['text_file_url'])
                    ?.toString()
                    .trim()
                    .isNotEmpty ==
                true;
        if (hasBaseContent &&
            baseLevel.isNotEmpty &&
            baseLevel.toLowerCase() == targetLevel.toLowerCase()) {
          editionLevel = null;
        }
      }

      if (editionLevel != null && editionLevel.trim().isNotEmpty) {
        final targetLevel = editionLevel.trim();
        final targetTokens = parseEditionTokens(targetLevel);

        // Build source groups so a grouped label like "B1 to B2" matches its row.
        final tokensBySource = <String, List<String>>{};
        for (final raw in editions) {
          final pdfUrl = raw['pdf_url']?.toString().trim() ?? '';
          final textUrl = raw['text_file_url']?.toString().trim() ?? '';
          final key = '$pdfUrl|$textUrl';
          tokensBySource
              .putIfAbsent(key, () => [])
              .addAll(parseEditionTokens(raw['level'], raw['levels']));
        }

        for (final raw in editions) {
          final rowLevel = raw['level']?.toString().trim() ?? '';
          final rowTokens = parseEditionTokens(rowLevel, raw['levels']);
          final pdfUrl = raw['pdf_url']?.toString().trim() ?? '';
          final textUrl = raw['text_file_url']?.toString().trim() ?? '';
          final groupTokens = tokensBySource['$pdfUrl|$textUrl'] ?? rowTokens;
          final groupLabel = formatEditionLabel(groupTokens);

          final exactMatch =
              rowLevel.toLowerCase() == targetLevel.toLowerCase() ||
              groupLabel.toLowerCase() == targetLevel.toLowerCase();
          final tokenMatch =
              targetTokens.isNotEmpty &&
              targetTokens.any((t) => rowTokens.contains(t));
          if (exactMatch || tokenMatch) {
            edition = Map<String, dynamic>.from(raw);
            resolvedDisplayLevel = groupLabel.isNotEmpty
                ? groupLabel
                : rowLevel;
            break;
          }
        }
        if (edition == null && editions.length == 1) {
          edition = Map<String, dynamic>.from(editions.first);
          final rowTokens = parseEditionTokens(
            edition['level'],
            edition['levels'],
          );
          final formatted = formatEditionLabel(rowTokens);
          resolvedDisplayLevel = formatted.isNotEmpty
              ? formatted
              : edition['level']?.toString();
        }
      }
      if (edition != null) {
        final pdfUrl = edition['pdf_url']?.toString().trim() ?? '';
        final textUrl = edition['text_file_url']?.toString().trim() ?? '';
        final effectiveLevel = resolvedDisplayLevel ?? edition['level'];
        row = {
          ...row,
          'level': effectiveLevel,
          'novel_chapters': const [],
          'novel_text_file_url': textUrl.isEmpty ? null : textUrl,
          'synthetic_chapter_id': '${novelId}_edition_$effectiveLevel',
          'hide_chapter_tab': pdfUrl.isNotEmpty,
          'audio_url': null,
          'audio_timestamps_url': null,
          'audio_storage_path': null,
          'audio_timestamps_storage_path': null,
        };
        if (pdfUrl.isNotEmpty) {
          final pdf = await const NovelPdfTextService().load(
            pdfUrl,
            remote['title']?.toString() ?? 'Novel',
          );
          if (pdf.text.trim().isEmpty && textUrl.isEmpty) {
            throw const FormatException('PDF has no readable text.');
          }
          row = {
            ...row,
            'reader_pdf_path': pdf.localPath,
            'reader_pdf_page_offsets': pdf.text.trim().isEmpty
                ? const <int>[]
                : pdf.pageOffsets,
            if (pdf.text.trim().isNotEmpty) 'novel_text_file_url': null,
            if (pdf.text.trim().isNotEmpty)
              'novel_chapters': [
                {
                  'id': '${novelId}_edition_$effectiveLevel',
                  'novel_id': novelId,
                  'title': remote['title'],
                  'sort_order': 1,
                  'text': pdf.text,
                  'translation': '',
                },
              ],
          };
        }
      } else if (originalChapterCount == 0) {
        row = {...row, 'hide_chapter_tab': false};
      }
      row = await _applyNovelTextFile(row);
      await _writeNovelCache(cacheKey, jsonEncode(row));
    } catch (_) {
      final cached = await _readNovelCache(cacheKey);
      if (cached is! String) rethrow;
      final decoded = jsonDecode(cached);
      if (decoded is! Map) rethrow;
      row = Map<String, dynamic>.from(decoded);
    }
    final novel = Novel.fromMap(await _withSignedChapterAudio(row));
    final chaptersWithText = novel.chapters
        .where((chapter) => chapter.text.trim().isNotEmpty)
        .length;
    final chaptersWithAudio = novel.chapters
        .where((chapter) => chapter.hasRecordedAudioConfigured)
        .length;
    AppLogger.log(
      'Novel loaded: ${novel.chapters.length} chapters total, '
      '$chaptersWithText with text, $chaptersWithAudio with audio/timestamps. '
      'Audio preparation is chapter-by-chapter; missing later chapters are allowed.',
      name: 'NOVEL_AUDIO',
    );
    if (novel.wordDictionary.isNotEmpty) {
      _wordDictionaries[novel.id] = Future.value(novel.wordDictionary);
    }
    return novel;
  }

  /// Loads the canonical text lazily and merges it into the chapter metadata.
  /// The raw file is cached by URL, so reopening a novel does not download it
  /// again and a failed refresh can still use the last good copy.
  Future<Map<String, dynamic>> _applyNovelTextFile(
    Map<String, dynamic> row,
  ) async {
    final url = (row['novel_text_file_url'] ?? row['text_file_url'])
        ?.toString()
        .trim();
    if (url == null || url.isEmpty) return row;

    final text = await _loadNovelTextFile(url);
    if (text == null || text.trim().isEmpty) return row;
    return mergeNovelTextFile(row, text);
  }

  /// Merges downloaded plain-text novel content into [row]'s `novel_chapters`.
  ///
  /// Supports both novels that already have chapter metadata rows and novels
  /// with no `novel_chapters` rows (either split by `Chapter N` headings or as
  /// a single plain-text file).
  @visibleForTesting
  static Map<String, dynamic> mergeNovelTextFile(
    Map<String, dynamic> row,
    String text,
  ) {
    final content = NovelTextFileParser.parseContent(text);
    final parsed = row['hide_chapter_tab'] == true
        ? const <int, NovelTextFileEntry>{}
        : content.chapters;
    final chapters = (row['novel_chapters'] as List? ?? const [])
        .whereType<Map>()
        .map((raw) => Map<String, dynamic>.from(raw))
        .toList();
    final novelId = row['id']?.toString() ?? 'novel';
    final editionId = row['synthetic_chapter_id']?.toString();
    final introduction = content.introduction;
    final introChapter = introduction == null || introduction.isEmpty
        ? null
        : <String, dynamic>{
            'id': '${editionId ?? novelId}_introduction',
            'novel_id': row['id'],
            'title': 'نبذة عن الرواية',
            'sort_order': -1,
            'text': introduction,
            'translation': '',
          };

    Map<String, dynamic> withIntroduction() => {
      ...row,
      'novel_chapters': [if (introChapter != null) introChapter, ...chapters],
    };

    if (chapters.isEmpty) {
      if (parsed.isNotEmpty) {
        final numbers = parsed.keys.toList()..sort();
        for (final number in numbers) {
          final entry = parsed[number]!;
          final subtitle = entry.subtitle;
          final title = (subtitle != null && subtitle.isNotEmpty)
              ? 'Chapter $number: $subtitle'
              : 'Chapter $number';
          chapters.add({
            'id': '${editionId ?? novelId}_chapter_$number',
            'novel_id': row['id'],
            'title': title,
            'sort_order': number,
            'text': entry.text,
            if (entry.summary != null) 'summary_points': [entry.summary],
            'translation': '',
          });
        }
        return withIntroduction();
      }

      final plainText = NovelTextFileParser.formatPlainText(
        NovelTextFileParser.withoutIntroduction(text),
      );
      if (plainText.isEmpty) return withIntroduction();
      final novelTitle = row['title']?.toString().trim();
      chapters.add({
        'id': row['synthetic_chapter_id'] ?? '${novelId}_chapter_1',
        'novel_id': row['id'],
        'title': (novelTitle != null && novelTitle.isNotEmpty)
            ? novelTitle
            : 'Chapter 1',
        'sort_order': 1,
        'text': plainText,
        'translation': '',
      });
      return withIntroduction();
    }

    if (parsed.isEmpty) {
      if (chapters.length == 1 &&
          (chapters.first['text']?.toString().trim().isEmpty ?? true)) {
        final plainText = NovelTextFileParser.formatPlainText(
          NovelTextFileParser.withoutIntroduction(text),
        );
        if (plainText.isNotEmpty) {
          chapters.first['text'] = plainText;
          return withIntroduction();
        }
      }
      return withIntroduction();
    }

    for (var index = 0; index < chapters.length; index++) {
      final chapter = chapters[index];
      final order = (chapter['sort_order'] as num?)?.toInt();
      final number = parsed.containsKey(order)
          ? order
          : (parsed.containsKey(index + 1) ? index + 1 : null);
      final entry = number == null ? null : parsed[number];
      if (entry != null) {
        chapter['text'] = entry.text;
        if (entry.summary != null) chapter['summary_points'] = [entry.summary];
      }
    }
    return withIntroduction();
  }

  Future<String?> _loadNovelTextFile(String url) async {
    final cleanUrl = url.replaceFirst(r'\://', '://');
    final key = 'novel_text_${md5.convert(utf8.encode(cleanUrl)).toString()}';
    final cached = await _readNovelCache(key);
    if (cached is String && cached.trim().isNotEmpty) return cached;
    try {
      final response = await http
          .get(Uri.parse(cleanUrl))
          .timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('Novel text file returned ${response.statusCode}');
      }
      final text = utf8.decode(response.bodyBytes, allowMalformed: true);
      if (text.trim().isEmpty) throw StateError('Novel text file is empty');
      await _writeNovelCache(key, text);
      return text;
    } catch (error, stackTrace) {
      AppLogger.log(
        'Could not download novel text file; using cached copy when available.',
        name: 'NOVEL_TEXT',
        error: error,
        stackTrace: stackTrace,
      );
      return cached is String && cached.trim().isNotEmpty ? cached : null;
    }
  }

  Future<dynamic> _readNovelCache(String key) async {
    final box = await _openNovelCache();
    return box.get(key);
  }

  Future<void> _writeNovelCache(String key, String value) async {
    try {
      final box = await _openNovelCache();
      await box.put(key, value);
    } catch (_) {
      // Offline cache failures must not prevent the online library from loading.
    }
  }

  Future<Box<dynamic>> _openNovelCache() async {
    if (Hive.isBoxOpen(_novelCacheBox)) {
      return Hive.box<dynamic>(_novelCacheBox);
    }
    return Hive.openBox<dynamic>(_novelCacheBox);
  }

  Future<Map<String, dynamic>> _withSignedChapterAudio(
    Map<String, dynamic> row,
  ) async {
    final chapters = row['novel_chapters'];
    if (chapters is! List) return row;
    final novelAudioPath = row['audio_storage_path']?.toString();
    final novelTimestampsPath = row['audio_timestamps_storage_path']
        ?.toString();
    final novelAudioRevision = (row['audio_revision'] as num?)?.toInt() ?? 1;
    final novelAudioUrl = row['audio_url']?.toString();
    final novelTimestampsUrl = row['audio_timestamps_url']?.toString();
    final resolved = chapters.whereType<Map>().map((chapter) {
      final copy = Map<String, dynamic>.from(chapter);
      final chapterText = copy['text']?.toString().trim() ?? '';
      if (chapterText.isEmpty) {
        copy['recorded_audio_configured'] = false;
        AppLogger.log(
          'Skipping audio URL resolution for chapter ${copy['sort_order'] ?? copy['id']}: text is missing.',
          name: 'NOVEL_AUDIO',
        );
        return copy;
      }

      final chapterAudioPath = copy['audio_storage_path']?.toString();
      final chapterTimestampsPath = copy['audio_timestamps_storage_path']
          ?.toString();
      final chapterAudioUrl = copy['audio_url']?.toString();
      final hasChapterAudio = chapterAudioPath?.isNotEmpty == true;
      final useNovelAudio = !hasChapterAudio;
      final hasChapterUrls = chapterAudioUrl?.isNotEmpty == true;
      final useNovelUrls = !hasChapterUrls && novelAudioUrl?.isNotEmpty == true;
      if (useNovelUrls) {
        copy['audio_url'] = novelAudioUrl;
        copy['audio_timestamps_url'] = novelTimestampsUrl;
      }
      copy['audio_storage_path'] = useNovelAudio
          ? novelAudioPath
          : chapterAudioPath;
      copy['audio_timestamps_storage_path'] = useNovelAudio
          ? novelTimestampsPath
          : chapterTimestampsPath;
      final directAudio = Uri.tryParse(
        copy['audio_storage_path']?.toString() ?? '',
      );
      if (directAudio != null &&
          (directAudio.scheme == 'https' || directAudio.scheme == 'http')) {
        copy['audio_url'] = directAudio.toString();
      }
      final directTimestamps = Uri.tryParse(
        copy['audio_timestamps_storage_path']?.toString() ?? '',
      );
      if (directTimestamps != null &&
          (directTimestamps.scheme == 'https' ||
              directTimestamps.scheme == 'http')) {
        copy['audio_timestamps_url'] = directTimestamps.toString();
      }
      copy['recorded_audio_configured'] =
          (copy['audio_url']?.toString().isNotEmpty ?? false) ||
          (copy['audio_storage_path']?.toString().isNotEmpty ?? false);
      if (useNovelAudio || useNovelUrls) {
        copy['audio_revision'] = novelAudioRevision;
      }
      return copy;
    }).toList();
    return {...row, 'novel_chapters': resolved};
  }

  Future<NovelChapter> resolveChapterAudio(NovelChapter chapter) async {
    final directUrl = Uri.tryParse(chapter.audioStoragePath ?? '');
    if (directUrl != null &&
        (directUrl.scheme == 'https' || directUrl.scheme == 'http')) {
      return chapter.copyWith(audioUrl: directUrl.toString());
    }
    if (chapter.hasPreGeneratedAudio || chapter.text.trim().isEmpty) {
      return chapter;
    }
    final audioPath = chapter.audioStoragePath;
    final timestampsPath = chapter.audioTimestampsStoragePath;
    if (audioPath == null || audioPath.isEmpty) {
      return chapter;
    }
    final stopwatch = Stopwatch()..start();
    AppLogger.log(
      'Signing URLs for chapter ${chapter.order} (${chapter.id}) on demand.',
      name: 'NOVEL_AUDIO',
    );
    try {
      final urls = await _createSignedAudioUrls(audioPath, timestampsPath);
      AppLogger.log(
        'Signed chapter ${chapter.order} URLs in ${stopwatch.elapsedMilliseconds}ms.',
        name: 'NOVEL_AUDIO',
      );
      return chapter.copyWith(
        audioUrl: urls[0],
        audioTimestampsUrl: urls.length > 1 ? urls[1] : null,
      );
    } catch (error, stackTrace) {
      AppLogger.log(
        'Could not sign URLs for chapter ${chapter.order} (${chapter.id}).',
        name: 'NOVEL_AUDIO',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<List<String>> _createSignedAudioUrls(
    String audioPath,
    String? timestampsPath,
  ) => Future.wait([
    _resolveNovelAudioUrl(audioPath),
    if (timestampsPath?.isNotEmpty == true)
      _resolveNovelAudioUrl(timestampsPath!),
  ]);

  Future<String> _resolveNovelAudioUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
      return Future.value(value);
    }
    var objectPath = value.replaceFirst(RegExp(r'^/+'), '');
    if (objectPath.startsWith('novel-audio/')) {
      objectPath = objectPath.substring('novel-audio/'.length);
    }
    return Future.value(
      _client.storage.from('novel-audio').getPublicUrl(objectPath),
    );
  }

  Future<bool> hasActiveSubscription() async {
    await PaymentSettingsService.instance.ensureLoaded();
    if (!PaymentSettingsService.instance.isEnabled) return true;
    if (_client.auth.currentUser == null) return false;
    final rows = await _client
        .from('student_novel_subscriptions')
        .select('id')
        .gt('expires_at', DateTime.now().toUtc().toIso8601String())
        .limit(1);
    return rows.isNotEmpty;
  }

  Future<List<NovelSubscriptionPlan>> fetchSubscriptionPlans() async {
    final rows = await _client
        .from('novel_subscription_plans')
        .select()
        .eq('is_active', true)
        .order('sort_order');
    return rows
        .whereType<Map>()
        .map(
          (row) =>
              NovelSubscriptionPlan.fromMap(Map<String, dynamic>.from(row)),
        )
        .toList();
  }

  Future<Map<String, dynamic>> fetchLibrarySubscriptionStatus() async {
    if (_client.auth.currentUser == null)
      return const {'has_subscription': false, 'seconds_used': 0};
    final raw = await _client.rpc('get_library_subscription_status');
    return Map<String, dynamic>.from(raw as Map);
  }

  Future<NovelWord?> findWord(String novelId, String word) async {
    final normalized = normalizeNovelWord(word);
    if (normalized.isEmpty) return null;

    // A meaning authored for this novel is contextual and must always win
    // over a generic Google translation.
    Object? dictionaryError;
    NovelWord? contextualWord;
    try {
      final dictionary = novelId.startsWith('edu_video_')
          ? <String, NovelWord>{}
          : await _loadWordDictionary(novelId);
      final storedWord = dictionary[normalized];
      if (storedWord != null && storedWord.arabicMeaning.trim().isNotEmpty) {
        contextualWord = _withSelectedWord(storedWord, word);
        if (contextualWord.meanings.isNotEmpty) return contextualWord;
      }
    } catch (error) {
      dictionaryError = error;
    }

    final cache = await _openWordCache();
    final cacheKey = 'gdict_$normalized';
    final cached = cache.get(cacheKey);
    if (cached is Map) {
      final result = NovelWord.fromMap(Map<String, dynamic>.from(cached), word);
      if (contextualWord != null) {
        if (result.meanings.isNotEmpty) {
          return _withMeanings(contextualWord, result.meanings);
        }
      } else {
        return _withSelectedWord(result, word);
      }
    }

    try {
      final res = await _externalWordLookup(normalized);
      final result = NovelWord(
        word: word,
        arabicMeaning: res.translatedText,
        contextMeaning: res.partOfSpeech.isNotEmpty
            ? 'نوع الكلمة: ${res.partOfSpeech}'
            : '',
        transcription: res.phonetic,
        ukTranscription: res.ukPhonetic,
        usTranscription: res.usPhonetic,
        audioUrl: res.audioUrl,
        partOfSpeech: res.partOfSpeech,
        meanings: {
          for (final meaning in res.meanings)
            meaning.partOfSpeech: meaning.translations,
        },
      );

      await cache.put(cacheKey, {
        'word': result.word,
        'arabic_meaning': result.arabicMeaning,
        'context_meaning': result.contextMeaning,
        'transcription': result.transcription,
        'uk_transcription': result.ukTranscription,
        'us_transcription': result.usTranscription,
        'audio_url': result.audioUrl,
        'part_of_speech': result.partOfSpeech,
        'meanings': result.meanings,
        'cached_at': DateTime.now().toUtc().toIso8601String(),
      });

      return contextualWord == null
          ? result
          : _withMeanings(contextualWord, result.meanings);
    } catch (_) {
      if (contextualWord != null) return contextualWord;
      if (dictionaryError != null) throw dictionaryError;
      rethrow;
    }
  }

  NovelWord _withMeanings(NovelWord word, Map<String, List<String>> meanings) =>
      NovelWord(
        word: word.word,
        arabicMeaning: word.arabicMeaning,
        contextMeaning: word.contextMeaning,
        transcription: word.transcription,
        ukTranscription: word.ukTranscription,
        usTranscription: word.usTranscription,
        novelTitle: word.novelTitle,
        chapterNumber: word.chapterNumber,
        audioUrl: word.audioUrl,
        partOfSpeech: word.partOfSpeech,
        meanings: meanings,
      );

  NovelWord _withSelectedWord(NovelWord result, String selectedWord) =>
      NovelWord(
        word: selectedWord,
        arabicMeaning: result.arabicMeaning,
        contextMeaning: result.contextMeaning,
        transcription: result.transcription,
        ukTranscription: result.ukTranscription,
        usTranscription: result.usTranscription,
        novelTitle: result.novelTitle,
        chapterNumber: result.chapterNumber,
        audioUrl: result.audioUrl,
        partOfSpeech: result.partOfSpeech,
        meanings: result.meanings,
      );

  Future<Map<String, NovelWord>> _loadWordDictionary(String novelId) async {
    final pending = _wordDictionaries[novelId];
    if (pending != null) return pending;

    final request = _fetchWordDictionary(novelId);
    _wordDictionaries[novelId] = request;
    try {
      return await request;
    } catch (_) {
      _wordDictionaries.remove(novelId);
      rethrow;
    }
  }

  Future<Map<String, NovelWord>> _fetchWordDictionary(String novelId) async {
    final customLoader = _wordDictionaryLoader;
    if (customLoader != null) return customLoader(novelId);
    final rows = await _client
        .from('novel_words')
        .select('word,arabic_meaning,context_meaning,transcription')
        .eq('novel_id', novelId);
    final dictionary = <String, NovelWord>{};
    for (final row in rows) {
      final word = NovelWord.fromMap(Map<String, dynamic>.from(row), '');
      final normalized = normalizeNovelWord(word.word);
      if (normalized.isNotEmpty &&
          (dictionary[normalized] == null ||
              dictionary[normalized]!.arabicMeaning.isEmpty)) {
        dictionary[normalized] = word;
      }
    }
    return dictionary;
  }

  static Future<WordResult> _lookupExternalWord(String word) =>
      FreeDictionaryService.lookupWord(word: word);

  Future<Box<dynamic>> _openWordCache() async {
    if (Hive.isBoxOpen(_wordCacheBox)) {
      return Hive.box<dynamic>(_wordCacheBox);
    }
    return Hive.openBox<dynamic>(_wordCacheBox);
  }

  Future<Set<String>> loadHighlights(String chapterId) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return {};
    final rows = await _client
        .from('novel_annotations')
        .select('selected_text')
        .eq('student_id', userId)
        .eq('chapter_id', chapterId)
        .eq('annotation_type', 'highlight');
    return rows
        .map((row) => row['selected_text']?.toString().toLowerCase())
        .whereType<String>()
        .toSet();
  }

  Future<Map<String, String>> loadNotes(String chapterId) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return {};
    final rows = await _client
        .from('novel_annotations')
        .select('selected_text,note')
        .eq('student_id', userId)
        .eq('chapter_id', chapterId)
        .eq('annotation_type', 'note');
    return {
      for (final row in rows)
        if (row['selected_text'] is String && row['note'] is String)
          normalizeNovelWord(row['selected_text'] as String):
              row['note'] as String,
    };
  }

  Future<void> saveWord({
    required String novelId,
    required NovelWord word,
    required String novelTitle,
    required int chapterNumber,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw StateError('سجّل الدخول لحفظ الكلمات.');
    await VocabularyCacheService.instance.save(
      userId: userId,
      novelId: novelId,
      word: word,
      novelTitle: novelTitle,
      chapterNumber: chapterNumber,
    );
  }

  Future<List<NovelWord>> loadSavedWords({
    String? novelId,
    int offset = 0,
    int limit = 30,
    String? queryText,
  }) async {
    if (offset < 0) throw RangeError.value(offset, 'offset');
    if (limit <= 0) throw RangeError.value(limit, 'limit');
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return const [];
    return VocabularyCacheService.instance.load(
      userId: userId,
      novelId: novelId,
      offset: offset,
      limit: limit,
      queryText: queryText,
    );
    /* Legacy remote load query intentionally disabled: vocabulary is local-only.
    var query = _client
        .from('acquired_novel_words')
        .select(
          'word,arabic_meaning,context_meaning,transcription,uk_transcription,us_transcription,novel_title,chapter_number',
        )
        .eq('student_id', userId);
    if (novelId != null) query = query.eq('novel_id', novelId);
    final trimmedQuery = queryText?.trim();
    if (trimmedQuery != null && trimmedQuery.isNotEmpty) {
      final escapedQuery = trimmedQuery
          .replaceAll(r'\', r'\\')
          .replaceAll('"', r'\"');
      final pattern = '"%$escapedQuery%"';
      final filters = <String>[
        'word.ilike.$pattern',
        'novel_title.ilike.$pattern',
      ];
      final chapterMatch = RegExp(
        r'^(?:(?:شابتر|فصل|chapter)\s*)?(\d+)$',
        caseSensitive: false,
      ).firstMatch(trimmedQuery);
      if (chapterMatch != null) {
        filters.add('chapter_number.eq.${chapterMatch.group(1)}');
      }
      query = query.or(filters.join(','));
    }
    final rows = await query
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1);
    return rows
        .whereType<Map>()
        .map((row) => NovelWord.fromMap(Map<String, dynamic>.from(row), ''))
        .toList();
  }

    */
  }

  Future<int> countSavedWords({String? novelId}) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return 0;
    return VocabularyCacheService.instance.count(
      userId: userId,
      novelId: novelId,
    );
  }

  Future<void> saveAnnotation({
    required String novelId,
    required String chapterId,
    required String selectedText,
    required String type,
    String? note,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw StateError('سجّل الدخول لحفظ علامات القراءة.');
    await _client.from('novel_annotations').upsert({
      'student_id': userId,
      'novel_id': novelId,
      'chapter_id': chapterId,
      'selected_text': selectedText,
      'annotation_type': type,
      'note': note,
    }, onConflict: 'student_id,chapter_id,selected_text,annotation_type');
  }

  Future<Map<String, NovelChapterQuizResult>> loadQuizResults(
    String novelId,
  ) async {
    try {
      final box = await Hive.openBox<dynamic>(_quizCacheBox);
      final raw = box.get('results_$novelId');
      if (raw is! String) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final results = <String, NovelChapterQuizResult>{};
      for (final entry in decoded.entries) {
        if (entry.value is! Map) continue;
        results[entry.key.toString()] = NovelChapterQuizResult.fromMap(
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
      return results;
    } catch (_) {
      return const {};
    }
  }

  Future<void> saveChapterQuizResult(
    String novelId,
    NovelChapterQuizResult result,
  ) async {
    try {
      final current = Map<String, NovelChapterQuizResult>.from(
        await loadQuizResults(novelId),
      );
      final existing = current[result.chapterId];
      if (existing == null || result.correctCount >= existing.correctCount) {
        current[result.chapterId] = result;
      }
      final box = await Hive.openBox<dynamic>(_quizCacheBox);
      await box.put(
        'results_$novelId',
        jsonEncode({
          for (final entry in current.entries) entry.key: entry.value.toMap(),
        }),
      );
    } catch (_) {}
  }
}
