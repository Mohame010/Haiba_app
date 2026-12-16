import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../novels/data/free_dictionary_service.dart';
import 'podcast_cache_service.dart';

class PodcastWordContextInfo {
  const PodcastWordContextInfo({
    required this.word,
    required this.arabicMeaning,
    required this.partOfSpeech,
    required this.partOfSpeechArabic,
    required this.phonetic,
    required this.sentenceEnglish,
    required this.sentenceArabic,
    required this.reasonArabic,
    this.reasonEnglish = '',
    this.englishDefinition = '',
    this.synonyms = const [],
  });

  final String word;
  final String arabicMeaning;
  final String partOfSpeech;
  final String partOfSpeechArabic;
  final String phonetic;
  final String sentenceEnglish;
  final String sentenceArabic;
  final String reasonArabic;
  final String reasonEnglish;
  final String englishDefinition;
  final List<String> synonyms;
}

/// Free Google Translate + Dictionary service for podcast paragraphs and
/// contextual word explanations ("ليه الكلمة جات هنا؟"), with local disk caching.
class PodcastTranslationService {
  PodcastTranslationService._();
  static final PodcastTranslationService instance =
      PodcastTranslationService._();

  final Map<String, Map<String, String>> _episodeMemoryCache = {};
  final Map<String, Future<String>> _inFlightParagraphs = {};
  final Map<String, PodcastWordContextInfo> _wordContextCache = {};

  /// Stable cache key for an English paragraph.
  String keyForParagraph(String englishText) {
    final normalized = englishText.trim().replaceAll(RegExp(r'\s+'), ' ');
    return 'ar_v3_${md5.convert(utf8.encode("contextual_gemini_v2:$normalized"))}';
  }

  /// Loads cached translations from disk into memory for [episodeId].
  Future<Map<String, String>> loadEpisodeCache(String episodeId) async {
    if (_episodeMemoryCache.containsKey(episodeId)) {
      return _episodeMemoryCache[episodeId]!;
    }
    final disk = await PodcastCacheService.instance.getCachedTranslations(
      episodeId,
    );
    _episodeMemoryCache[episodeId] = Map<String, String>.from(disk);
    return _episodeMemoryCache[episodeId]!;
  }

  /// Returns cached translation immediately if available.
  String? getCachedSync(String episodeId, String englishText) {
    final key = keyForParagraph(englishText);
    return _episodeMemoryCache[episodeId]?[key];
  }

  /// Translates [englishText] to Arabic via free Google Translate and caches it
  /// to disk under [episodeId].
  Future<String> translateParagraph({
    required String episodeId,
    required String englishText,
  }) async {
    final clean = englishText.trim();
    if (clean.isEmpty) return '';

    final epCache = await loadEpisodeCache(episodeId);
    final key = keyForParagraph(clean);
    final existing = epCache[key];
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }

    final flightKey = '${episodeId}_$key';
    if (_inFlightParagraphs.containsKey(flightKey)) {
      return _inFlightParagraphs[flightKey]!;
    }

    final future = _fetchAndCacheParagraph(episodeId, key, clean);
    _inFlightParagraphs[flightKey] = future;
    try {
      return await future;
    } finally {
      _inFlightParagraphs.remove(flightKey);
    }
  }

  Future<String> _fetchAndCacheParagraph(
    String episodeId,
    String key,
    String englishText,
  ) async {
    final translated = await translateTextFree(englishText);
    if (translated.isNotEmpty) {
      final epCache = _episodeMemoryCache.putIfAbsent(episodeId, () => {});
      epCache[key] = translated;
      unawaited(
        PodcastCacheService.instance.saveCachedTranslations(episodeId, epCache),
      );
    }
    return translated;
  }

  Future<void> cacheParagraph({
    required String episodeId,
    required String englishText,
    required String translation,
  }) async {
    final clean = translation.trim();
    if (clean.isEmpty) return;
    final cache = await loadEpisodeCache(episodeId);
    cache[keyForParagraph(englishText)] = clean;
    await PodcastCacheService.instance.saveCachedTranslations(episodeId, cache);
  }

  Future<void> cacheParagraphs({
    required String episodeId,
    required List<String> sources,
    required List<String> translations,
  }) async {
    if (sources.length != translations.length) return;
    final cache = await loadEpisodeCache(episodeId);
    for (var i = 0; i < sources.length; i++) {
      final clean = translations[i].trim();
      if (clean.isNotEmpty) cache[keyForParagraph(sources[i])] = clean;
    }
    await PodcastCacheService.instance.saveCachedTranslations(episodeId, cache);
  }

  /// Free Google Translate (`gtx`) with MyMemory fallback.
  Future<String> translateTextFree(
    String text, {
    String from = 'en',
    String to = 'ar',
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return '';

    try {
      final uri = Uri.parse(
        'https://translate.googleapis.com/translate_a/single'
        '?client=gtx&sl=$from&tl=$to&dt=t&q=${Uri.encodeComponent(clean)}',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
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
      debugPrint('[PodcastTranslationService] Google translate error: $e');
    }

    // Free fallback: MyMemory
    try {
      final uri = Uri.https('api.mymemory.translated.net', '/get', {
        'q': clean,
        'langpair': '$from|$to',
      });
      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final result = (data['responseData']?['translatedText'] ?? '')
            .toString()
            .trim();
        if (result.isNotEmpty) return result;
      }
    } catch (_) {}

    return '';
  }

  /// Extracts a focused context window (up to ~14 words) around [targetWord]
  /// from [fullText] so translation APIs receive the exact local context.
  String extractSmartContextWindow(String fullText, String targetWord) {
    final cleanFull = fullText.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleanFull.isEmpty) return '';
    final words = cleanFull.split(' ');
    if (words.length <= 16) return cleanFull;

    final needle = targetWord
        .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
        .toLowerCase();
    int hitIdx = -1;
    if (needle.isNotEmpty) {
      for (int i = 0; i < words.length; i++) {
        final w = words[i]
            .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
            .toLowerCase();
        if (w == needle || w.contains(needle)) {
          hitIdx = i;
          break;
        }
      }
    }
    if (hitIdx == -1) return words.take(14).join(' ');
    final start = (hitIdx - 6).clamp(0, words.length - 1);
    final end = (hitIdx + 7).clamp(start + 1, words.length);
    return words.sublist(start, end).join(' ');
  }

  String extractFocusedPhrase(String sentence, String targetWord) {
    final words = sentence.trim().replaceAll(RegExp(r'\s+'), ' ').split(' ');
    if (words.length <= 8) return words.join(' ');

    final needle = targetWord
        .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
        .toLowerCase();
    final hitIdx = words.indexWhere(
      (word) =>
          word.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase() == needle,
    );
    if (hitIdx < 0) return extractSmartContextWindow(sentence, targetWord);
    final start = (hitIdx - 4).clamp(0, words.length - 1);
    final end = (hitIdx + 5).clamp(start + 1, words.length);
    return words.sublist(start, end).join(' ');
  }

  /// Looks up a word's meaning AND explains why it was used in [sentence]
  /// using smart context-window translation + Google Translate (`dt=t,bd,md,ex`) + DictionaryAPI.
  Future<PodcastWordContextInfo> lookupWordWithReason({
    required String word,
    required String sentence,
    String? preloadedMeaning,
  }) async {
    final cleanWord = word.replaceAll(RegExp(r"[^a-zA-Z'-]"), '').trim();
    final smartSentence = extractSmartContextWindow(sentence, cleanWord);
    final focusedPhrase = extractFocusedPhrase(smartSentence, cleanWord);
    final cacheKey = '${cleanWord.toLowerCase()}||$smartSentence';
    if (_wordContextCache.containsKey(cacheKey)) {
      return _wordContextCache[cacheKey]!;
    }

    String arabicMeaning = preloadedMeaning?.trim() ?? '';
    String pos = '';
    String phonetic = '/$cleanWord/';
    String englishDef = '';
    final synonyms = <String>[];
    final candidateMeanings = <String>[];

    // 1. Call Google Translate with rich parameters + smart context sentence in parallel
    final googleWordUri = Uri.parse(
      'https://translate.googleapis.com/translate_a/single'
      '?client=gtx&sl=en&tl=ar&dt=t&dt=bd&dt=md&dt=ex'
      '&q=${Uri.encodeComponent(cleanWord)}',
    );
    final dictUri = Uri.https(
      'api.dictionaryapi.dev',
      '/api/v2/entries/en/${Uri.encodeComponent(cleanWord.toLowerCase())}',
    );

    final results = await Future.wait([
      http
          .get(googleWordUri)
          .timeout(const Duration(seconds: 7))
          .catchError((_) => http.Response('', 500)),
      http
          .get(dictUri)
          .timeout(const Duration(seconds: 5))
          .catchError((_) => http.Response('', 500)),
      if (smartSentence.isNotEmpty)
        translateTextFree(smartSentence)
      else
        Future.value(''),
      if (focusedPhrase.isNotEmpty)
        translateTextFree(focusedPhrase)
      else
        Future.value(''),
    ]);

    final googleRes = results[0] as http.Response;
    final dictRes = results[1] as http.Response;
    final sentenceArabic = results[2] as String;
    final focusedPhraseArabic = results[3] as String;

    // Parse Google Translate rich payload
    if (googleRes.statusCode == 200) {
      try {
        final dynamic data = jsonDecode(googleRes.body);
        if (data is List) {
          if (arabicMeaning.isEmpty && data.isNotEmpty && data[0] is List) {
            final buf = StringBuffer();
            for (final part in (data[0] as List)) {
              if (part is List && part.isNotEmpty && part[0] != null) {
                buf.write(part[0].toString());
              }
            }
            arabicMeaning = buf.toString().trim();
          }

          if (data.length > 1 && data[1] is List) {
            final parsedMeanings = parseWordMeanings(data);
            if (parsedMeanings.isNotEmpty) {
              pos = parsedMeanings.first.partOfSpeech;
              for (final pm in parsedMeanings) {
                candidateMeanings.addAll(pm.translations);
              }
            }
          }

          if (data.length > 12 && data[12] is List) {
            for (final group in (data[12] as List)) {
              if (group is List && group.length > 1) {
                if (pos.isEmpty && group[0] != null) {
                  pos = group[0].toString();
                }
                final defs = group[1];
                if (defs is List && defs.isNotEmpty && defs[0] is List) {
                  final firstDef = (defs[0] as List);
                  if (firstDef.isNotEmpty && firstDef[0] != null) {
                    englishDef = firstDef[0].toString().trim();
                    break;
                  }
                }
              }
            }
          }
        }
      } catch (_) {}
    }

    // Smart Context Matching: if any candidate Arabic meaning appears in the
    // translated context sentence, prefer it as the contextual meaning!
    if (sentenceArabic.isNotEmpty && candidateMeanings.isNotEmpty) {
      for (final cand in candidateMeanings) {
        final cleanCand = cand.trim();
        if (cleanCand.length >= 2 && sentenceArabic.contains(cleanCand)) {
          arabicMeaning = cleanCand;
          break;
        }
      }
    }

    // Parse DictionaryAPI for phonetic, definition, and synonyms
    if (dictRes.statusCode == 200) {
      try {
        final dynamic dictData = jsonDecode(dictRes.body);
        final parsedPhonetics = parseDictionaryApiPhonetics(dictData);
        if (parsedPhonetics.phonetic.isNotEmpty) {
          phonetic = parsedPhonetics.phonetic;
        }
        if (dictData is List && dictData.isNotEmpty) {
          final meanings = dictData[0]['meanings'] as List<dynamic>? ?? [];
          for (final m in meanings) {
            if (m is! Map) continue;
            if (pos.isEmpty) {
              pos = m['partOfSpeech']?.toString() ?? '';
            }
            final defs = m['definitions'] as List<dynamic>? ?? [];
            if (englishDef.isEmpty && defs.isNotEmpty && defs[0] is Map) {
              englishDef = defs[0]['definition']?.toString().trim() ?? '';
            }
            final syns = m['synonyms'] as List<dynamic>? ?? [];
            for (final s in syns.take(3)) {
              final str = s.toString().trim();
              if (str.isNotEmpty && !synonyms.contains(str)) {
                synonyms.add(str);
              }
            }
          }
        }
      } catch (_) {}
    }

    final posAr = _partOfSpeechToArabic(pos);
    final reasonEn = _buildSimpleContextualReasonEnglish(
      word: cleanWord,
      pos: pos,
      englishDef: englishDef,
      focusedPhrase: focusedPhrase,
      sentenceEnglish: smartSentence,
    );
    final translatedReasonAr = await translateTextFree(
      reasonEn,
      from: 'en',
      to: 'ar',
    );
    final reason = translatedReasonAr.trim().isNotEmpty
        ? translatedReasonAr.trim()
        : _buildSimpleContextualReason(
            word: cleanWord,
            pos: pos,
            posAr: posAr,
            arabicMeaning: arabicMeaning,
            focusedPhrase: focusedPhrase,
            focusedPhraseArabic: focusedPhraseArabic,
            sentenceArabic: sentenceArabic,
          );

    final info = PodcastWordContextInfo(
      word: cleanWord,
      arabicMeaning: arabicMeaning.isNotEmpty ? arabicMeaning : 'غير متوفر',
      partOfSpeech: pos,
      partOfSpeechArabic: posAr,
      phonetic: phonetic,
      sentenceEnglish: smartSentence,
      sentenceArabic: sentenceArabic,
      reasonArabic: reason,
      reasonEnglish: reasonEn,
      englishDefinition: englishDef,
      synonyms: synonyms,
    );

    _wordContextCache[cacheKey] = info;
    return info;
  }

  /// Explains a full sentence or phrase by translating it and breaking down
  /// its key vocabulary in context.
  Future<String> explainSentenceContext({
    required String sentence,
    String from = 'en',
    String to = 'ar',
  }) async {
    final clean = sentence.trim();
    if (clean.isEmpty) return '';

    return (await translateTextFree(clean, from: from, to: to)).trim();
  }

  String _buildSimpleContextualReason({
    required String word,
    required String pos,
    required String posAr,
    required String arabicMeaning,
    required String focusedPhrase,
    required String focusedPhraseArabic,
    required String sentenceArabic,
  }) {
    final lower = word.toLowerCase();
    final phraseAr = focusedPhraseArabic.trim().isNotEmpty
        ? focusedPhraseArabic.trim()
        : sentenceArabic.trim();
    final meaning = arabicMeaning.trim();

    if (lower.endsWith('ing') && (pos == 'verb' || pos.isEmpty)) {
      return phraseAr.isNotEmpty
          ? 'بنستخدمها هنا لما نحب نعبر عن القيام بفعل مستمر أو نشاط: «$phraseAr»'
          : 'بنستخدمها هنا لما نحب نعبر عن القيام بفعل ما';
    }
    if (lower.endsWith('ed') && (pos == 'verb' || pos.isEmpty)) {
      return phraseAr.isNotEmpty
          ? 'بنستخدمها هنا للتعبير عن حدث تم في الماضي: «$phraseAr»'
          : 'بنستخدمها هنا للتعبير عن حدث في الماضي';
    }
    if (pos == 'noun') {
      return phraseAr.isNotEmpty
          ? 'جاءت هنا كاسم للدلالة على ($meaning) في جملة: «$phraseAr»'
          : 'جاءت هنا كاسم بمعنى ($meaning)';
    }
    if (pos == 'verb') {
      return phraseAr.isNotEmpty
          ? 'جاءت هنا كفعل للتعبير عن ($meaning) في جملة: «$phraseAr»'
          : 'جاءت هنا كفعل للتعبير عن ($meaning)';
    }
    if (pos == 'adjective') {
      return phraseAr.isNotEmpty
          ? 'جاءت هنا كصفة لوصف الشيء أو الشخص بـ ($meaning): «$phraseAr»'
          : 'جاءت هنا كصفة بمعنى ($meaning)';
    }
    if (pos == 'adverb') {
      return phraseAr.isNotEmpty
          ? 'جاءت هنا لتوضح طريقة حدوث الفعل ($meaning): «$phraseAr»'
          : 'جاءت هنا لتوضيح كيفية حدوث الفعل ($meaning)';
    }
    if (pos == 'preposition') {
      return phraseAr.isNotEmpty
          ? 'أداة ربط بتوضح العلاقة أو الاتجاه في الجملة: «$phraseAr»'
          : 'أداة ربط بتوضح العلاقة في الجملة';
    }
    if (phraseAr.isNotEmpty) {
      return 'معناها في الجملة هنا: «$phraseAr»';
    }
    return meaning.isNotEmpty
        ? 'تعني هنا: $meaning'
        : 'تُستخدم لإتمام معنى الجملة';
  }

  String _buildSimpleContextualReasonEnglish({
    required String word,
    required String pos,
    required String englishDef,
    required String focusedPhrase,
    required String sentenceEnglish,
  }) {
    final lower = word.toLowerCase();
    final phraseEn = focusedPhrase.trim().isNotEmpty
        ? focusedPhrase.trim()
        : sentenceEnglish.trim();
    final def = englishDef.trim();
    final defPart = def.isNotEmpty ? ' ($def)' : '';

    if (lower.endsWith('ing') && (pos == 'verb' || pos.isEmpty)) {
      return phraseEn.isNotEmpty
          ? 'Used here to express an ongoing action or activity$defPart: "$phraseEn"'
          : 'Used here to express an ongoing action or activity$defPart.';
    }
    if (lower.endsWith('ed') && (pos == 'verb' || pos.isEmpty)) {
      return phraseEn.isNotEmpty
          ? 'Used here to describe a past action or event$defPart: "$phraseEn"'
          : 'Used here to describe a past action or event$defPart.';
    }
    if (pos == 'noun') {
      return phraseEn.isNotEmpty
          ? 'Used here as a noun$defPart in: "$phraseEn"'
          : (def.isNotEmpty
                ? 'Used here as a noun meaning: $def'
                : 'Used here as a noun in this context.');
    }
    if (pos == 'verb') {
      return phraseEn.isNotEmpty
          ? 'Used here as a verb$defPart in: "$phraseEn"'
          : (def.isNotEmpty
                ? 'Used here as a verb meaning: $def'
                : 'Used here as a verb in this context.');
    }
    if (pos == 'adjective') {
      return phraseEn.isNotEmpty
          ? 'Used here as an adjective$defPart to describe something in: "$phraseEn"'
          : (def.isNotEmpty
                ? 'Used here as an adjective meaning: $def'
                : 'Used here as an adjective in this context.');
    }
    if (pos == 'adverb') {
      return phraseEn.isNotEmpty
          ? 'Used here as an adverb$defPart to show how the action happens in: "$phraseEn"'
          : (def.isNotEmpty
                ? 'Used here as an adverb meaning: $def'
                : 'Used here as an adverb in this context.');
    }
    if (pos == 'preposition') {
      return phraseEn.isNotEmpty
          ? 'Used as a preposition to show relationship or direction in: "$phraseEn"'
          : 'Used as a preposition to show relationship in the sentence.';
    }
    if (phraseEn.isNotEmpty) {
      return def.isNotEmpty
          ? 'Meaning here ($def) in: "$phraseEn"'
          : 'Used in this context: "$phraseEn"';
    }
    return def.isNotEmpty
        ? 'Meaning here: $def'
        : 'Used to complete the meaning of the sentence.';
  }

  String _partOfSpeechToArabic(String pos) {
    switch (pos.trim().toLowerCase()) {
      case 'noun':
        return 'اسم';
      case 'verb':
        return 'فعل';
      case 'adjective':
        return 'صفة';
      case 'adverb':
        return 'ظرف / حال';
      case 'preposition':
        return 'حرف جر';
      case 'conjunction':
        return 'أداة ربط';
      case 'pronoun':
        return 'ضمير';
      case 'interjection':
        return 'تعجب';
      case 'determiner':
      case 'article':
        return 'أداة تعريف/تحديد';
      default:
        return pos.trim();
    }
  }
}
