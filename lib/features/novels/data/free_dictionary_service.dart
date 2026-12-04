import 'dart:convert';
import 'package:http/http.dart' as http;

import '../../core/network/internet_connection_mixin.dart';

class WordMeaning {
  const WordMeaning({required this.partOfSpeech, required this.translations});

  final String partOfSpeech;
  final List<String> translations;
}

class WordResult {
  final String originalWord;
  final String translatedText;
  final String phonetic; // النطق الصوتي مثل: /həˈləʊ/
  final String ukPhonetic; // النطق البريطاني (UK)
  final String usPhonetic; // النطق الأمريكي (US)
  final String audioUrl; // رابط ملف الصوت للنطق
  final String partOfSpeech; // نوع الكلمة (noun, verb...)
  final List<WordMeaning> meanings;

  WordResult({
    required this.originalWord,
    required this.translatedText,
    required this.phonetic,
    this.ukPhonetic = '',
    this.usPhonetic = '',
    required this.audioUrl,
    required this.partOfSpeech,
    this.meanings = const [],
  });
}

class WordPhonetic {
  const WordPhonetic({
    required this.word,
    required this.phonetic,
    this.ukPhonetic = '',
    this.usPhonetic = '',
    this.imageUrl = '',
  });

  final String word;
  final String phonetic;
  final String ukPhonetic;
  final String usPhonetic;
  final String imageUrl;
}

class AccentPhonetics {
  const AccentPhonetics({
    this.phonetic = '',
    this.ukPhonetic = '',
    this.usPhonetic = '',
    this.audioUrl = '',
  });

  final String phonetic;
  final String ukPhonetic;
  final String usPhonetic;
  final String audioUrl;

  bool get hasAny =>
      ukPhonetic.isNotEmpty ||
      usPhonetic.isNotEmpty ||
      (phonetic.isNotEmpty && phonetic != 'غير متوفر');
}

AccentPhonetics parseDictionaryApiPhonetics(dynamic data) {
  if (data is! List || data.isEmpty) return const AccentPhonetics();

  var generic = '';
  var uk = '';
  var us = '';
  var audio = '';

  for (final rawEntry in data) {
    if (rawEntry is! Map) continue;
    final direct = rawEntry['phonetic']?.toString().trim() ?? '';
    if (generic.isEmpty && direct.isNotEmpty) {
      generic = direct;
    }

    final phoneticsList = rawEntry['phonetics'];
    if (phoneticsList is! List) continue;
    for (final rawItem in phoneticsList) {
      if (rawItem is! Map) continue;
      final text = rawItem['text']?.toString().trim() ?? '';
      final itemAudio = rawItem['audio']?.toString().trim() ?? '';
      if (audio.isEmpty && itemAudio.isNotEmpty) {
        audio = itemAudio;
      }
      if (text.isEmpty) continue;
      if (generic.isEmpty) {
        generic = text;
      }
      final lowerAudio = itemAudio.toLowerCase();
      if (_isUkAudioUrl(lowerAudio)) {
        if (uk.isEmpty) uk = text;
      } else if (_isUsAudioUrl(lowerAudio)) {
        if (us.isEmpty) us = text;
      }
    }
  }

  return AccentPhonetics(
    phonetic: generic.isNotEmpty ? generic : (uk.isNotEmpty ? uk : us),
    ukPhonetic: uk,
    usPhonetic: us,
    audioUrl: audio,
  );
}

bool _isUkAudioUrl(String lowerAudio) =>
    lowerAudio.contains('-uk.') ||
    lowerAudio.contains('-uk-') ||
    lowerAudio.contains('_uk.') ||
    lowerAudio.contains('/uk/');

bool _isUsAudioUrl(String lowerAudio) =>
    lowerAudio.contains('-us.') ||
    lowerAudio.contains('-us-') ||
    lowerAudio.contains('_us.') ||
    lowerAudio.contains('/us/');

AccentPhonetics parseWiktionaryPhonetics(String wikitext) {
  if (wikitext.trim().isEmpty) return const AccentPhonetics();

  // Focus on the English section if multiple languages exist.
  final englishSectionMatch = RegExp(
    r'==\s*English\s*==([\s\S]*?)(?=\n==[^=]|$)',
  ).firstMatch(wikitext);
  final scope = englishSectionMatch?.group(1) ?? wikitext;

  var uk = '';
  var us = '';
  var generic = '';

  final linePattern = RegExp(r'^.*\{\{IPA\|en\|([^}]+)\}\}.*$', multiLine: true);
  for (final match in linePattern.allMatches(scope)) {
    final fullLine = match.group(0) ?? '';
    final ipaBody = match.group(1) ?? '';
    final ipaMatches = RegExp(r'/[^/|]+/').allMatches(ipaBody);
    if (ipaMatches.isEmpty) continue;
    final ipa = ipaMatches.first.group(0)!.trim();
    if (ipa.isEmpty) continue;
    if (generic.isEmpty) generic = ipa;

    final lowerLine = fullLine.toLowerCase();
    final hasUkTag = RegExp(
      r'\{\{(?:a|accent)\|(?:[^}]*\b)?(?:uk|rp|received pronunciation|british)(?:\b[^}]*)?\}\}|a=(?:uk|rp)\b',
    ).hasMatch(lowerLine);
    final hasUsTag = RegExp(
      r'\{\{(?:a|accent)\|(?:[^}]*\b)?(?:us|ga|genam|general american|american)(?:\b[^}]*)?\}\}|a=(?:us|ga)\b',
    ).hasMatch(lowerLine);

    if (hasUkTag && uk.isEmpty) {
      uk = ipa;
    }
    if (hasUsTag && us.isEmpty) {
      us = ipa;
    }
    if (!hasUkTag && !hasUsTag && uk.isEmpty && us.isEmpty) {
      // Unqualified IPA in Wiktionary applies to both unless overridden later.
      generic = ipa;
    }
  }

  return AccentPhonetics(
    phonetic: generic.isNotEmpty ? generic : (uk.isNotEmpty ? uk : us),
    ukPhonetic: uk,
    usPhonetic: us,
  );
}

String parseWiktionaryResponse(dynamic response) {
  if (response is! Map) return '';
  final pages = response['query']?['pages'];
  if (pages is! Map) return '';
  for (final page in pages.values) {
    if (page is! Map) continue;
    final revisions = page['revisions'];
    if (revisions is List && revisions.isNotEmpty && revisions.first is Map) {
      final firstRev = revisions.first as Map;
      final content =
          firstRev['*']?.toString() ??
          firstRev['slots']?['main']?['*']?.toString() ??
          '';
      if (content.isNotEmpty) return content;
    }
  }
  return '';
}

List<String> extractEnglishWords(String text) => RegExp(
  r"[A-Za-z]+(?:['\u2019-][A-Za-z]+)*",
).allMatches(text).map((match) => match.group(0)!).toList(growable: false);

List<String> extractWords(String text) => RegExp(
  r"[A-Za-z\u00C0-\u024F\u0600-\u06FF]+(?:['\u2019-][A-Za-z\u00C0-\u024F\u0600-\u06FF]+)*",
).allMatches(text).map((match) => match.group(0)!).toList(growable: false);

String parseWikipediaThumbnail(dynamic response) {
  if (response is! Map) return '';
  final query = response['query'];
  if (query is! Map) return '';
  final pages = query['pages'];
  if (pages is! Map || pages.isEmpty) return '';
  for (final page in pages.values) {
    if (page is Map) {
      final thumbnail = page['thumbnail'];
      if (thumbnail is Map) {
        final source = thumbnail['source']?.toString().trim() ?? '';
        if (source.isNotEmpty) return source;
      }
    }
  }
  return '';
}

String parseCommonsThumbnail(dynamic response) {
  if (response is! Map) return '';
  final pages = response['query']?['pages'];
  if (pages is! Map) return '';
  for (final page in pages.values) {
    final imageInfo = page is Map ? page['imageinfo'] : null;
    if (imageInfo is List && imageInfo.isNotEmpty && imageInfo.first is Map) {
      final info = imageInfo.first as Map;
      final thumbnail = info['thumburl']?.toString().trim() ?? '';
      if (thumbnail.isNotEmpty) return thumbnail;
      final original = info['url']?.toString().trim() ?? '';
      if (original.isNotEmpty) return original;
    }
  }
  return '';
}

List<WordMeaning> parseWordMeanings(dynamic response) {
  if (response is! List || response.length < 2) return const [];

  final meanings = <WordMeaning>[];
  final visited = <String>{};

  void visit(dynamic value) {
    if (value is! List) return;

    if (value.length > 1 && value.first is String) {
      final partOfSpeech = (value.first as String).trim();
      if (_isPartOfSpeech(partOfSpeech)) {
        final translations = <String>[];
        _collectArabicTranslations(value[1], translations);
        final uniqueTranslations = translations.toSet().toList();
        final key =
            '${partOfSpeech.toLowerCase()}:${uniqueTranslations.join('|')}';
        if (uniqueTranslations.isNotEmpty && visited.add(key)) {
          meanings.add(
            WordMeaning(
              partOfSpeech: partOfSpeech,
              translations: uniqueTranslations,
            ),
          );
        }
        return;
      }
    }

    for (final item in value) {
      visit(item);
    }
  }

  visit(response[1]);
  return meanings;
}

bool _isPartOfSpeech(String value) => const {
  'noun',
  'verb',
  'adjective',
  'adverb',
  'pronoun',
  'preposition',
  'conjunction',
  'interjection',
  'determiner',
  'article',
  'اسم',
  'فعل',
  'صفة',
  'حال',
  'ضمير',
  'حرف جر',
  'حرف عطف',
}.contains(value.toLowerCase());

void _collectArabicTranslations(dynamic value, List<String> translations) {
  if (value is String) {
    final translation = value.trim();
    if (translation.isNotEmpty &&
        RegExp(r'[\u0600-\u06FF]').hasMatch(translation)) {
      translations.add(translation);
    }
    return;
  }
  if (value is List) {
    for (final item in value) {
      _collectArabicTranslations(item, translations);
    }
  }
}

class FreeDictionaryService with InternetConnectionMixin {
  const FreeDictionaryService();

  static final Map<String, AccentPhonetics> _englishPhoneticsCache = {};

  static Future<List<WordPhonetic>> lookupEnglishPhonetics(String text) async {
    final words = extractEnglishWords(text);
    if (words.isEmpty) return const [];

    final uniqueWords = <String>[];
    final seen = <String>{};
    for (final word in words) {
      final normalized = word.toLowerCase();
      if (seen.add(normalized)) uniqueWords.add(normalized);
    }

    final details = <String, AccentPhonetics>{};
    final searchableWords = uniqueWords.take(24).toList(growable: false);
    final results = await Future.wait(
      searchableWords.map(_lookupEnglishAccentPhonetics),
    );
    for (var index = 0; index < searchableWords.length; index++) {
      details[searchableWords[index]] = results[index];
    }

    return [
      for (final word in words)
        WordPhonetic(
          word: word,
          phonetic: details[word.toLowerCase()]?.phonetic ?? '',
          ukPhonetic: details[word.toLowerCase()]?.ukPhonetic ?? '',
          usPhonetic: details[word.toLowerCase()]?.usPhonetic ?? '',
        ),
    ];
  }

  static Future<List<WordPhonetic>> lookupWordVisuals({
    required String text,
    required String languageCode,
  }) async {
    final words = extractWords(text);
    if (words.isEmpty) return const [];

    final uniqueWords = <String>[];
    final seen = <String>{};
    for (final word in words) {
      final normalized = word.toLowerCase();
      if (seen.add(normalized)) uniqueWords.add(normalized);
    }

    final details = <String, ({AccentPhonetics phonetics, String imageUrl})>{};
    // Cap network work for very long paragraphs while still rendering every word.
    final searchableWords = uniqueWords.take(24).toList(growable: false);
    final results = await Future.wait(
      searchableWords.map((word) => _lookupWordDetails(word, languageCode)),
    );
    for (var index = 0; index < searchableWords.length; index++) {
      details[searchableWords[index]] = results[index];
    }

    return [
      for (final word in words)
        WordPhonetic(
          word: word,
          phonetic: details[word.toLowerCase()]?.phonetics.phonetic ?? '',
          ukPhonetic: details[word.toLowerCase()]?.phonetics.ukPhonetic ?? '',
          usPhonetic: details[word.toLowerCase()]?.phonetics.usPhonetic ?? '',
          imageUrl: details[word.toLowerCase()]?.imageUrl ?? '',
        ),
    ];
  }

  static Future<({AccentPhonetics phonetics, String imageUrl})>
  _lookupWordDetails(String word, String languageCode) async {
    final values = await Future.wait([
      languageCode == 'en'
          ? _lookupEnglishAccentPhonetics(word)
          : Future.value(const AccentPhonetics()),
      _lookupWordImage(word, languageCode),
    ]);
    return (
      phonetics: values[0] as AccentPhonetics,
      imageUrl: values[1] as String,
    );
  }

  static Future<AccentPhonetics> _lookupEnglishAccentPhonetics(
    String word,
  ) async {
    final normalized = word.trim().toLowerCase();
    if (normalized.isEmpty) return const AccentPhonetics();
    final cached = _englishPhoneticsCache[normalized];
    if (cached != null) return cached;

    var resolved = const AccentPhonetics();
    try {
      final uri = Uri.https(
        'api.dictionaryapi.dev',
        '/api/v2/entries/en/${Uri.encodeComponent(normalized)}',
      );
      final response = await http
          .get(
            uri,
            headers: const {
              'User-Agent': 'Q360Education/1.0 (educational word lookup)',
            },
          )
          .timeout(const Duration(seconds: 3));
      if (response.statusCode == 200) {
        resolved = parseDictionaryApiPhonetics(jsonDecode(response.body));
      }
    } catch (_) {
      // A missing phonetic must not make an otherwise successful translation fail.
    }

    if (resolved.ukPhonetic.isEmpty || resolved.usPhonetic.isEmpty) {
      final wiki = await _lookupWiktionaryPhonetics(normalized);
      resolved = AccentPhonetics(
        phonetic: resolved.phonetic.isNotEmpty
            ? resolved.phonetic
            : wiki.phonetic,
        ukPhonetic: resolved.ukPhonetic.isNotEmpty
            ? resolved.ukPhonetic
            : wiki.ukPhonetic,
        usPhonetic: resolved.usPhonetic.isNotEmpty
            ? resolved.usPhonetic
            : wiki.usPhonetic,
        audioUrl: resolved.audioUrl,
      );
    }

    if (resolved.hasAny) {
      _englishPhoneticsCache[normalized] = resolved;
    }
    return resolved;
  }

  static Future<AccentPhonetics> _lookupWiktionaryPhonetics(String word) async {
    try {
      final uri = Uri.https('en.wiktionary.org', '/w/api.php', {
        'action': 'query',
        'prop': 'revisions',
        'rvprop': 'content',
        'rvslots': 'main',
        'format': 'json',
        'titles': word,
        'origin': '*',
      });
      final response = await http
          .get(
            uri,
            headers: const {
              'User-Agent': 'Q360Education/1.0 (educational word lookup)',
            },
          )
          .timeout(const Duration(seconds: 3));
      if (response.statusCode != 200) return const AccentPhonetics();
      final wikitext = parseWiktionaryResponse(jsonDecode(response.body));
      if (wikitext.isEmpty) return const AccentPhonetics();
      return parseWiktionaryPhonetics(wikitext);
    } catch (_) {
      return const AccentPhonetics();
    }
  }

  static Future<String> _lookupWordImage(
    String word,
    String languageCode,
  ) async {
    final fallbackImage = Uri.https('loremflickr.com', '/320/240/$word', {
      'lock': '${word.toLowerCase().hashCode & 0x7fffffff}',
    }).toString();
    try {
      final wikipediaUri =
          Uri.https('$languageCode.wikipedia.org', '/w/api.php', {
            'action': 'query',
            'generator': 'search',
            'gsrsearch': word,
            'gsrlimit': '1',
            'prop': 'pageimages',
            'piprop': 'thumbnail',
            'pithumbsize': '240',
            'format': 'json',
            'origin': '*',
          });
      final commonsUri = Uri.https('commons.wikimedia.org', '/w/api.php', {
        'action': 'query',
        'generator': 'search',
        'gsrsearch': word,
        'gsrnamespace': '6',
        'gsrlimit': '1',
        'prop': 'imageinfo',
        'iiprop': 'url',
        'iiurlwidth': '320',
        'format': 'json',
        'origin': '*',
      });
      final responses = await Future.wait([
        http
            .get(
              wikipediaUri,
              headers: const {
                'User-Agent': 'Q360Education/1.0 (educational word lookup)',
              },
            )
            .timeout(const Duration(seconds: 3))
            .catchError((_) => http.Response('', 500)),
        http
            .get(
              commonsUri,
              headers: const {
                'User-Agent': 'Q360Education/1.0 (educational word lookup)',
              },
            )
            .timeout(const Duration(seconds: 3))
            .catchError((_) => http.Response('', 500)),
      ]);
      final wikipediaResponse = responses[0];
      if (wikipediaResponse.statusCode == 200) {
        final image = parseWikipediaThumbnail(
          jsonDecode(wikipediaResponse.body),
        );
        if (image.isNotEmpty) return image;
      }
      final commonsResponse = responses[1];
      if (commonsResponse.statusCode == 200) {
        final image = parseCommonsThumbnail(jsonDecode(commonsResponse.body));
        if (image.isNotEmpty) return image;
      }
      return fallbackImage;
    } catch (_) {
      // Images enrich the result but never block translation or transcription.
      return fallbackImage;
    }
  }

  static Future<WordResult> lookupWord({
    required String word,
    String fromLang = 'en',
    String toLang = 'ar',
  }) async {
    return const FreeDictionaryService()._lookupWord(
      word: word,
      fromLang: fromLang,
      toLang: toLang,
    );
  }

  Future<WordResult> _lookupWord({
    required String word,
    required String fromLang,
    required String toLang,
  }) => runWithInternetConnection(() async {
    final cleanWord = word.trim();

    // 1. ترجمة جوجل المجانية بالكامل وبدون أي API Key (أعلى دقة وسرعة)
    final googleUri = Uri.parse(
      'https://translate.googleapis.com/translate_a/single?client=gtx&sl=$fromLang&tl=$toLang&dt=t&dt=bd&q=${Uri.encodeComponent(cleanWord)}',
    );

    // The dictionary endpoint supports English words, not arbitrary text or languages.
    final shouldLookupDictionary =
        fromLang == 'en' && !RegExp(r'\s').hasMatch(cleanWord);
    final dictUri = Uri.https(
      'api.dictionaryapi.dev',
      '/api/v2/entries/en/${Uri.encodeComponent(cleanWord)}',
    );

    // Run translation and optional dictionary lookup together.
    Object? networkError;
    final responses = await Future.wait([
      http.get(googleUri).timeout(const Duration(seconds: 10)).catchError((e) {
        networkError = e;
        return http.Response('', 500);
      }),
      if (shouldLookupDictionary)
        http.get(dictUri).timeout(const Duration(seconds: 10)).catchError((e) {
          networkError ??= e;
          return http.Response('', 500);
        })
      else
        Future.value(http.Response('', 404)),
    ]);

    final googleRes = responses[0];
    final dictRes = responses[1];

    String translated = '';
    String pos = '';
    var meanings = const <WordMeaning>[];

    // استخراج الترجمة الدقيقة من Google Translate
    if (googleRes.statusCode == 200) {
      try {
        final dynamic data = jsonDecode(googleRes.body);
        if (data is List && data.isNotEmpty && data[0] is List) {
          final buffer = StringBuffer();
          for (final part in (data[0] as List)) {
            if (part is List && part.isNotEmpty && part[0] != null) {
              buffer.write(part[0].toString());
            }
          }
          translated = buffer.toString().trim();
        }

        // استخراج نوع الكلمة (noun, verb...) من معطيات جوجل إن وجدت
        if (data is List &&
            data.length > 1 &&
            data[1] is List &&
            (data[1] as List).isNotEmpty) {
          meanings = parseWordMeanings(data);
          if (meanings.isNotEmpty) pos = meanings.first.partOfSpeech;
        }
      } catch (_) {}
    }

    // بديل احتياطي في حال تعذر ترجمة جوجل
    if (translated.isEmpty && networkError == null) {
      try {
        final myMemoryUri = Uri.https('api.mymemory.translated.net', '/get', {
          'q': cleanWord,
          'langpair': '$fromLang|$toLang',
        });
        final myMemoryRes = await http
            .get(myMemoryUri)
            .timeout(const Duration(seconds: 5))
            .catchError((_) => http.Response('', 500));
        if (myMemoryRes.statusCode == 200) {
          final data = jsonDecode(myMemoryRes.body);
          translated = (data['responseData']?['translatedText'] ?? '')
              .toString()
              .trim();
        }
      } catch (_) {}
    }

    String phonetic = '';
    String ukPhonetic = '';
    String usPhonetic = '';
    String audio = '';

    // استخراج الـ Transcription والصوت إذا كانت الكلمة إنجليزية وموجودة في القاموس
    if (dictRes.statusCode == 200) {
      try {
        final dynamic dictData = jsonDecode(dictRes.body);
        final parsed = parseDictionaryApiPhonetics(dictData);
        phonetic = parsed.phonetic;
        ukPhonetic = parsed.ukPhonetic;
        usPhonetic = parsed.usPhonetic;
        audio = parsed.audioUrl;

        if (dictData is List && dictData.isNotEmpty && pos.isEmpty) {
          final firstEntry = dictData[0];
          final meaningsList = firstEntry['meanings'] as List<dynamic>? ?? [];
          if (meaningsList.isNotEmpty) {
            pos = meaningsList[0]['partOfSpeech']?.toString() ?? '';
          }
        }
      } catch (_) {}
    }

    if (shouldLookupDictionary &&
        (ukPhonetic.isEmpty || usPhonetic.isEmpty)) {
      final wiki = await _lookupWiktionaryPhonetics(cleanWord.toLowerCase());
      if (phonetic.isEmpty) phonetic = wiki.phonetic;
      if (ukPhonetic.isEmpty) ukPhonetic = wiki.ukPhonetic;
      if (usPhonetic.isEmpty) usPhonetic = wiki.usPhonetic;
    }

    if (shouldLookupDictionary) {
      final resolved = AccentPhonetics(
        phonetic: phonetic,
        ukPhonetic: ukPhonetic,
        usPhonetic: usPhonetic,
        audioUrl: audio,
      );
      if (resolved.hasAny) {
        _englishPhoneticsCache[cleanWord.toLowerCase()] = resolved;
      }
    }

    if (translated.isEmpty) {
      if (networkError != null) {
        throw networkError!;
      }
      throw Exception('لم يتم العثور على ترجمة');
    }

    if (audio.startsWith('//')) {
      audio = 'https:$audio';
    }

    if (audio.isEmpty && cleanWord.isNotEmpty) {
      audio =
          'https://translate.google.com/translate_tts?ie=UTF-8&client=tw-ob&tl=$fromLang&q=${Uri.encodeComponent(cleanWord)}';
    }

    return WordResult(
      originalWord: cleanWord,
      translatedText: translated,
      phonetic: phonetic.isNotEmpty ? phonetic : 'غير متوفر',
      ukPhonetic: ukPhonetic,
      usPhonetic: usPhonetic,
      audioUrl: audio,
      partOfSpeech: pos,
      meanings: meanings,
    );
  });
}
