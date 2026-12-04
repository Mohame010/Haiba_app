import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'dart:convert';
import '../domain/novel_entities.dart';
import '../domain/novel_word_normalizer.dart';
import 'free_dictionary_service.dart';
import '../../core/helpers/app_logger.dart';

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
    this._wordDictionaryLoader,
    ExternalNovelWordLookup? externalWordLookup,
  }) : _client = client ?? Supabase.instance.client,
       _externalWordLookup = externalWordLookup ?? _lookupExternalWord;

  final SupabaseClient _client;
  final NovelWordDictionaryLoader? _wordDictionaryLoader;
  final ExternalNovelWordLookup _externalWordLookup;
  static const _wordCacheBox = 'novel_word_cache';
  static const _novelCacheBox = 'novel_content_cache';
  static const _quizCacheBox = 'novel_quiz_results';
  final Map<String, Future<Map<String, NovelWord>>> _wordDictionaries = {};

  Future<List<Novel>> fetchNovels({
    String? level,
    int offset = 0,
    int limit = 10,
  }) async {
    var query = _client
        .from('novels')
        .select('*, novel_chapters(id,title,sort_order)')
        .eq('is_published', true)
        .eq('category', 'novel');
    if (level != null && level.isNotEmpty) {
      query = query.eq('level', level);
    }
    final cacheKey = 'list_${level ?? 'all'}_${offset}_$limit';
    try {
      final rows = await query
          .order('created_at', ascending: false)
          .range(offset, offset + limit - 1);
      final cachedRows = rows.whereType<Map>().toList(growable: false);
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

  Future<Novel?> fetchNovel(String novelId) async {
    Map<String, dynamic>? row;
    try {
      final remote = await _client
          .from('novels')
          .select('*, novel_chapters(*), novel_characters(*)')
          .eq('id', novelId)
          .eq('is_published', true)
          .maybeSingle();
      if (remote == null) return null;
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
      await _writeNovelCache('novel_$novelId', jsonEncode(row));
    } catch (_) {
      final cached = await _readNovelCache('novel_$novelId');
      if (cached is! String) rethrow;
      final decoded = jsonDecode(cached);
      if (decoded is! Map) rethrow;
      row = Map<String, dynamic>.from(decoded);
    }
    final novel = Novel.fromMap(await _withSignedChapterAudio(row!));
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
      final chapterTimestampsUrl = copy['audio_timestamps_url']?.toString();
      final hasChapterAudio =
          chapterAudioPath?.isNotEmpty == true &&
          chapterTimestampsPath?.isNotEmpty == true;
      final useNovelAudio = !hasChapterAudio;
      final hasChapterUrls =
          chapterAudioUrl?.isNotEmpty == true &&
          chapterTimestampsUrl?.isNotEmpty == true;
      final useNovelUrls =
          !hasChapterUrls &&
          novelAudioUrl?.isNotEmpty == true &&
          novelTimestampsUrl?.isNotEmpty == true;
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
      copy['recorded_audio_configured'] =
          ((copy['audio_url']?.toString().isNotEmpty ?? false) &&
              (copy['audio_timestamps_url']?.toString().isNotEmpty ?? false)) ||
          ((copy['audio_storage_path']?.toString().isNotEmpty ?? false) &&
              (copy['audio_timestamps_storage_path']?.toString().isNotEmpty ??
                  false));
      if (useNovelAudio || useNovelUrls) {
        copy['audio_revision'] = novelAudioRevision;
      }
      return copy;
    }).toList();
    return {...row, 'novel_chapters': resolved};
  }

  Future<NovelChapter> resolveChapterAudio(NovelChapter chapter) async {
    if (chapter.hasPreGeneratedAudio || chapter.text.trim().isEmpty) {
      return chapter;
    }
    final audioPath = chapter.audioStoragePath;
    final timestampsPath = chapter.audioTimestampsStoragePath;
    if (audioPath == null ||
        audioPath.isEmpty ||
        timestampsPath == null ||
        timestampsPath.isEmpty) {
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
      return chapter.copyWith(audioUrl: urls[0], audioTimestampsUrl: urls[1]);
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
    String timestampsPath,
  ) => Future.wait([
    _resolveNovelAudioUrl(audioPath),
    _resolveNovelAudioUrl(timestampsPath),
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
    return _client.storage
        .from('novel-audio')
        .createSignedUrl(objectPath, 60 * 60);
  }

  Future<bool> hasActiveSubscription() async {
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
        .select(
          'id,name,duration_days,price,currency,listening_limit_seconds,listening_period,open_novels_limit,open_all_novels,open_poetry,open_podcasts,is_discount,old_price,new_price,description',
        )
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
      final dictionary = await _loadWordDictionary(novelId);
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
    final payload = <String, dynamic>{
      'student_id': userId,
      'novel_id': novelId,
      'word': word.word,
      'arabic_meaning': word.arabicMeaning,
      'context_meaning': word.contextMeaning,
      'transcription': word.transcription,
      'uk_transcription': word.ukTranscription,
      'us_transcription': word.usTranscription,
      'novel_title': novelTitle,
      'chapter_number': chapterNumber,
    };
    try {
      await _client.from('acquired_novel_words').upsert(payload);
    } catch (e) {
      final err = e.toString().toLowerCase();
      if (err.contains('foreign key') || err.contains('fkey')) {
        final fallback = await _client
            .from('novels')
            .select('id')
            .limit(1)
            .maybeSingle();
        if (fallback != null && fallback['id'] != null) {
          payload['novel_id'] = fallback['id'] as String;
          await _client.from('acquired_novel_words').upsert(payload);
          return;
        }
      }
      rethrow;
    }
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

  Future<int> countSavedWords({String? novelId}) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return 0;
    var query = _client
        .from('acquired_novel_words')
        .select('word')
        .eq('student_id', userId);
    if (novelId != null) query = query.eq('novel_id', novelId);
    final rows = await query;
    return rows.length;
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
