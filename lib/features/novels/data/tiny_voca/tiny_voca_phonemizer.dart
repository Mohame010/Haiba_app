import 'dart:io';

import 'tiny_voca_g2p.dart';
import 'tiny_voca_symbols.dart';

class _ClauseToken {
  _ClauseToken({
    required this.raw,
    required this.normalized,
    required this.sourceStart,
    required this.sourceEnd,
    required this.isPunctuation,
    this.punctuationMark,
  });

  final String raw;
  final String normalized;
  final int sourceStart;
  final int sourceEnd;
  final bool isPunctuation;
  final String? punctuationMark;
}

class _SpokenWord {
  _SpokenWord({
    required this.raw,
    required this.lower,
    required this.sourceStart,
    required this.sourceEnd,
    required this.phones,
    required this.stressClass,
  });

  final String raw;
  final String lower;
  final int sourceStart;
  final int sourceEnd;
  List<TinyVocaPhone> phones;
  final String stressClass;
}

/// Pure-Dart English phonemizer compatible with `oddadmix/tiny-voca-english`.
///
/// Uses `lexicon.tsv` (124k CMUdict-derived IPA entries), function-word &
/// sentence-stress rules, morphology fallbacks, and `TinyVocaG2pModel` for
/// out-of-vocabulary words, while tracking exact character offsets for word
/// highlighting.
class TinyVocaPhonemizer {
  TinyVocaPhonemizer._({
    required Map<String, String> lexicon,
    required TinyVocaG2pModel? g2p,
  }) : _lexicon = lexicon,
       _g2p = g2p;

  static const int maxUtteranceTokens = 496; // model limit is 512

  final Map<String, String> _lexicon;
  final TinyVocaG2pModel? _g2p;
  final Map<String, List<TinyVocaPhone>> _wordCache = {};
  static const int _maxCachedWords = 2048;

  static Future<TinyVocaPhonemizer> loadFromDirectory(Directory dir) async {
    final lexiconFile = File('${dir.path}${Platform.pathSeparator}lexicon.tsv');
    if (!await lexiconFile.exists()) {
      throw FileSystemException(
        'Missing tiny-voca lexicon.tsv',
        lexiconFile.path,
      );
    }
    final lines = await lexiconFile.readAsLines();
    final lexicon = <String, String>{};
    for (final line in lines) {
      if (line.isEmpty) continue;
      final tab = line.indexOf('\t');
      if (tab <= 0) continue;
      lexicon[line.substring(0, tab)] = line.substring(tab + 1);
    }

    TinyVocaG2pModel? g2p;
    final g2pFile = File('${dir.path}${Platform.pathSeparator}g2p.npz');
    if (await g2pFile.exists()) {
      g2p = await TinyVocaG2pModel.loadFromDirectory(dir);
    }

    return TinyVocaPhonemizer._(lexicon: lexicon, g2p: g2p);
  }

  /// Phonemizes [text] into one or more utterances, each guaranteed to fit
  /// within [maxUtteranceTokens] while preserving exact character spans.
  List<TinyVocaTokenizedUtterance> phonemize(String text) {
    final tokens = _scanTokens(text);
    if (tokens.isEmpty) return const [];

    // Split into sentences / clauses so each utterance stays under maxTokens.
    final clauses = <List<_ClauseToken>>[];
    var current = <_ClauseToken>[];
    for (final token in tokens) {
      final isHonorificPeriod =
          token.isPunctuation &&
          token.punctuationMark == '.' &&
          current.isNotEmpty &&
          !current.last.isPunctuation &&
          const {
            'mr',
            'mrs',
            'ms',
            'dr',
            'prof',
            'rev',
            'hon',
            'pres',
            'gov',
            'capt',
            'cmdr',
            'lt',
            'col',
            'gen',
            'sgt',
            'st',
          }.contains(current.last.normalized);
      // Do not emit a pause after an abbreviation that belongs to the
      // following name ("Mr. Bates", "Dr. Watson").
      if (isHonorificPeriod) continue;
      current.add(token);
      if (token.isPunctuation &&
          const {
            '.',
            '!',
            '?',
            '…',
            ';',
            ':',
          }.contains(token.punctuationMark)) {
        clauses.add(current);
        current = <_ClauseToken>[];
      }
    }
    if (current.isNotEmpty) {
      clauses.add(current);
    }

    final utterances = <TinyVocaTokenizedUtterance>[];
    var pendingIds = <int>[kTinyVocaBosId];
    var pendingStress = <int>[0];
    var pendingSpans = <TinyVocaWordSpan>[];

    void flushUtterance() {
      final hasPhones = pendingIds.any(
        (id) => id >= 17 || id == kTinyVocaUnkId,
      );
      if (!hasPhones) {
        pendingIds = [kTinyVocaBosId];
        pendingStress = [0];
        pendingSpans = [];
        return;
      }
      pendingIds.add(kTinyVocaEosId);
      pendingStress.add(0);
      utterances.add(
        TinyVocaTokenizedUtterance(
          ids: pendingIds,
          stress: pendingStress,
          wordSpans: pendingSpans,
        ),
      );
      pendingIds = [kTinyVocaBosId];
      pendingStress = [0];
      pendingSpans = [];
    }

    for (final clause in clauses) {
      final built = _buildClauseTokens(clause);
      if (built.ids.isEmpty) continue;

      // If this single clause exceeds maxUtteranceTokens, split it at word level.
      if (built.ids.length + 2 > maxUtteranceTokens) {
        flushUtterance();
        utterances.addAll(_splitOversizedClause(clause));
        continue;
      }

      // If appending to current utterance would exceed limit, flush first.
      if (pendingIds.length + built.ids.length + 1 > maxUtteranceTokens) {
        flushUtterance();
      }

      final tokenOffset = pendingIds.length;
      pendingIds.addAll(built.ids);
      pendingStress.addAll(built.stress);
      for (final span in built.wordSpans) {
        pendingSpans.add(
          TinyVocaWordSpan(
            word: span.word,
            sourceStart: span.sourceStart,
            sourceEnd: span.sourceEnd,
            tokenStart: span.tokenStart + tokenOffset,
            tokenEnd: span.tokenEnd + tokenOffset,
          ),
        );
      }
    }
    flushUtterance();
    return utterances;
  }

  List<TinyVocaTokenizedUtterance> _splitOversizedClause(
    List<_ClauseToken> clause,
  ) {
    final result = <TinyVocaTokenizedUtterance>[];
    var start = 0;
    while (start < clause.length) {
      var end = (start + 45).clamp(start + 1, clause.length);
      while (end > start + 1) {
        final built = _buildClauseTokens(clause.sublist(start, end));
        if (built.ids.length + 2 <= maxUtteranceTokens) {
          final ids = [kTinyVocaBosId, ...built.ids, kTinyVocaEosId];
          final stress = [0, ...built.stress, 0];
          final spans = [
            for (final span in built.wordSpans)
              TinyVocaWordSpan(
                word: span.word,
                sourceStart: span.sourceStart,
                sourceEnd: span.sourceEnd,
                tokenStart: span.tokenStart + 1,
                tokenEnd: span.tokenEnd + 1,
              ),
          ];
          if (ids.any((id) => id >= 17 || id == kTinyVocaUnkId)) {
            result.add(
              TinyVocaTokenizedUtterance(
                ids: ids,
                stress: stress,
                wordSpans: spans,
              ),
            );
          }
          break;
        }
        end -= 5;
      }
      if (end <= start) end = start + 1;
      start = end;
    }
    return result;
  }

  TinyVocaTokenizedUtterance _buildClauseTokens(List<_ClauseToken> clause) {
    // Convert word runs in the clause using sentence stress & linking rules.
    final ids = <int>[];
    final stress = <int>[];
    final spans = <TinyVocaWordSpan>[];

    var wordBuffer = <_SpokenWord>[];

    void flushWords() {
      if (wordBuffer.isEmpty) return;
      _applySentenceStress(wordBuffer);
      _applyWordJoining(wordBuffer);
      for (final word in wordBuffer) {
        if (word.phones.isEmpty) continue;
        if (ids.isNotEmpty && (ids.last >= 17 || ids.last == kTinyVocaUnkId)) {
          ids.add(kTinyVocaSpId);
          stress.add(0);
        }
        final tokenStart = ids.length;
        for (final phone in word.phones) {
          final id = kTinyVocaSymbolToId[phone.symbol];
          if (id != null) {
            ids.add(id);
            stress.add(phone.stress);
          } else {
            ids.add(kTinyVocaUnkId);
            stress.add(0);
          }
        }
        final tokenEnd = ids.length;
        if (tokenEnd > tokenStart) {
          spans.add(
            TinyVocaWordSpan(
              word: word.raw,
              sourceStart: word.sourceStart,
              sourceEnd: word.sourceEnd,
              tokenStart: tokenStart,
              tokenEnd: tokenEnd,
            ),
          );
        }
      }
      wordBuffer = [];
    }

    for (final token in clause) {
      if (token.isPunctuation) {
        flushWords();
        final mark = token.punctuationMark;
        if (mark != null) {
          final markId = kTinyVocaSymbolToId[mark];
          if (markId != null && (ids.isEmpty || ids.last != markId)) {
            ids.add(markId);
            stress.add(0);
          }
        }
        continue;
      }

      // A single source token might expand to multiple spoken words (e.g. numbers).
      final spokenParts = _expandTokenToSpokenWords(token.normalized);
      if (spokenParts.isEmpty) continue;
      final subWords = <_SpokenWord>[];
      for (final part in spokenParts) {
        final phones = _lookupWord(part);
        if (phones.isEmpty) continue;
        subWords.add(
          _SpokenWord(
            raw: token.raw,
            lower: part,
            sourceStart: token.sourceStart,
            sourceEnd: token.sourceEnd,
            phones: phones,
            stressClass: _functionWordStressClass(part),
          ),
        );
      }
      if (subWords.length == 1) {
        wordBuffer.add(subWords.first);
      } else if (subWords.length > 1) {
        // Multi-word expansion (like "1998"): keep one combined word span.
        flushWords();
        _applySentenceStress(subWords);
        _applyWordJoining(subWords);
        if (ids.isNotEmpty && (ids.last >= 17 || ids.last == kTinyVocaUnkId)) {
          ids.add(kTinyVocaSpId);
          stress.add(0);
        }
        final tokenStart = ids.length;
        for (var i = 0; i < subWords.length; i++) {
          if (i > 0) {
            ids.add(kTinyVocaSpId);
            stress.add(0);
          }
          for (final phone in subWords[i].phones) {
            final id = kTinyVocaSymbolToId[phone.symbol];
            ids.add(id ?? kTinyVocaUnkId);
            stress.add(id != null ? phone.stress : 0);
          }
        }
        final tokenEnd = ids.length;
        if (tokenEnd > tokenStart) {
          spans.add(
            TinyVocaWordSpan(
              word: token.raw,
              sourceStart: token.sourceStart,
              sourceEnd: token.sourceEnd,
              tokenStart: tokenStart,
              tokenEnd: tokenEnd,
            ),
          );
        }
      }
    }
    flushWords();
    return TinyVocaTokenizedUtterance(
      ids: ids,
      stress: stress,
      wordSpans: spans,
    );
  }

  List<_ClauseToken> _scanTokens(String text) {
    final result = <_ClauseToken>[];
    // Matches words (with internal apostrophes or hyphens) or numbers or punctuation.
    final regex = RegExp(
      r"[A-Za-z]+(?:['’][A-Za-z]+)*|\d+(?:[.,]\d+)*(?:st|nd|rd|th)?|[.,?!;:\x22'()—…“”‘’\-]+",
    );
    for (final match in regex.allMatches(text)) {
      final raw = match.group(0)!;
      final start = match.start;
      final end = match.end;
      if (RegExp(r'^[A-Za-z0-9]').hasMatch(raw)) {
        final normalized = raw.replaceAll('’', "'").toLowerCase();
        result.add(
          _ClauseToken(
            raw: raw,
            normalized: normalized,
            sourceStart: start,
            sourceEnd: end,
            isPunctuation: false,
          ),
        );
      } else {
        // Map smart punctuation to model's punctuation symbols.
        final mapped = _normalizePunctuation(raw);
        for (final ch in mapped.split('')) {
          if (kTinyVocaPunctuation.contains(ch)) {
            result.add(
              _ClauseToken(
                raw: raw,
                normalized: ch,
                sourceStart: start,
                sourceEnd: end,
                isPunctuation: true,
                punctuationMark: ch,
              ),
            );
          }
        }
      }
    }
    return result;
  }

  String _normalizePunctuation(String raw) {
    var s = raw
        .replaceAll('...', '…')
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('‘', "'")
        .replaceAll('’', "'")
        .replaceAll('--', '—');
    if (s == '-') s = '—';
    return s;
  }

  List<String> _expandTokenToSpokenWords(String token) {
    final honorific = switch (token.toLowerCase()) {
      'mr' => 'mister',
      'mrs' => 'missus',
      'ms' => 'miss',
      'dr' => 'doctor',
      'prof' => 'professor',
      'rev' => 'reverend',
      'capt' => 'captain',
      'col' => 'colonel',
      'gen' => 'general',
      'sgt' => 'sergeant',
      _ => null,
    };
    if (honorific != null) return [honorific];

    if (RegExp(r'^\d+$').hasMatch(token)) {
      final n = int.tryParse(token);
      if (n != null && n >= 0 && n <= 999999999) {
        return _numberToWords(n);
      }
    }
    final ordinalMatch = RegExp(r'^(\d+)(st|nd|rd|th)$').firstMatch(token);
    if (ordinalMatch != null) {
      final n = int.tryParse(ordinalMatch.group(1)!);
      if (n != null && n >= 0 && n <= 999999) {
        return _ordinalToWords(n);
      }
    }
    if (RegExp(r'^\d+\.\d+$').hasMatch(token)) {
      final parts = token.split('.');
      final whole = int.tryParse(parts[0]);
      if (whole != null) {
        final words = [..._numberToWords(whole), 'point'];
        for (final digit in parts[1].split('')) {
          words.add(_digitWord(int.parse(digit)));
        }
        return words;
      }
    }
    if (RegExp(r'^\d{1,3}(?:,\d{3})+$').hasMatch(token)) {
      final n = int.tryParse(token.replaceAll(',', ''));
      if (n != null) return _numberToWords(n);
    }
    return [token];
  }

  List<TinyVocaPhone> _lookupWord(String word) {
    final cached = _wordCache[word];
    if (cached != null) return cached;

    final resolved = _resolveWordPhones(word);
    if (resolved.isNotEmpty) {
      if (_wordCache.length >= _maxCachedWords) {
        _wordCache.remove(_wordCache.keys.first);
      }
      _wordCache[word] = resolved;
    }
    return resolved;
  }

  List<TinyVocaPhone> _resolveWordPhones(String word) {
    // 1. Weak/function word base form
    final fnForm = _kFunctionWordForms[word];
    if (fnForm != null) {
      return parseTinyVocaLexiconPhones(fnForm);
    }

    // 2. Direct lexicon lookup
    final direct = _lexicon[word];
    if (direct != null) {
      return parseTinyVocaLexiconPhones(direct);
    }

    // 3. Regular morphology fallback (e.g. possessive 's, -s, -ed, -ing, -ly)
    if (word.endsWith("'s") && word.length > 2) {
      final stem = word.substring(0, word.length - 2);
      final stemPhones = _lexicon[stem];
      if (stemPhones != null) {
        return _addPluralSuffix(parseTinyVocaLexiconPhones(stemPhones));
      }
    }
    if (word.endsWith('s') && word.length > 3 && !word.endsWith('ss')) {
      final stem = word.substring(0, word.length - 1);
      final stemPhones = _lexicon[stem];
      if (stemPhones != null) {
        return _addPluralSuffix(parseTinyVocaLexiconPhones(stemPhones));
      }
    }
    if (word.endsWith('ly') && word.length > 4) {
      final stem = word.substring(0, word.length - 2);
      final stemPhones = _lexicon[stem];
      if (stemPhones != null) {
        return [
          ...parseTinyVocaLexiconPhones(stemPhones),
          const TinyVocaPhone('l', 0),
          const TinyVocaPhone('i', 0),
        ];
      }
    }

    // 4. Neural G2P model for unknown words (character names, invented words)
    if (_g2p != null) {
      final predicted = _g2p.predictPhones(word);
      if (predicted.isNotEmpty) return predicted;
    }

    return const [];
  }

  List<TinyVocaPhone> _addPluralSuffix(List<TinyVocaPhone> stem) {
    if (stem.isEmpty) return stem;
    final last = stem.last.symbol;
    if (const {'s', 'z', 'ʃ', 'ʒ', 'tʃ', 'dʒ'}.contains(last)) {
      return [
        ...stem,
        const TinyVocaPhone('ᵻ', 0),
        const TinyVocaPhone('z', 0),
      ];
    }
    if (const {'p', 't', 'k', 'f', 'θ'}.contains(last)) {
      return [...stem, const TinyVocaPhone('s', 0)];
    }
    return [...stem, const TinyVocaPhone('z', 0)];
  }

  String _functionWordStressClass(String word) =>
      _kFunctionWordClass[word] ?? 'c';

  void _applySentenceStress(List<_SpokenWord> words) {
    var primaryFollows = false;
    for (var i = words.length - 1; i >= 0; i--) {
      final w = words[i];
      switch (w.stressClass) {
        case 'u':
          w.phones = _unstress(w.phones);
        case 'uf':
          w.phones = (i == words.length - 1)
              ? _promote(w.phones)
              : _unstress(w.phones);
        case 'ur':
          w.phones = primaryFollows ? _unstress(w.phones) : _promote(w.phones);
        case 's':
          w.phones = primaryFollows ? w.phones : _promote(w.phones);
        default:
          break;
      }
      if (w.phones.any((p) => p.stress == 1)) {
        primaryFollows = true;
      }
    }
    if (words.isNotEmpty &&
        !words.any((w) => w.phones.any((p) => p.stress > 0))) {
      for (var i = words.length - 1; i >= 0; i--) {
        if (words[i].phones.any((p) => kTinyVocaVowels.contains(p.symbol))) {
          words[i].phones = _promote(words[i].phones);
          break;
        }
      }
    }
  }

  void _applyWordJoining(List<_SpokenWord> words) {
    for (var i = 0; i + 1 < words.length; i++) {
      final curr = words[i];
      final next = words[i + 1];
      if (curr.phones.isEmpty || next.phones.isEmpty) continue;
      if (!kTinyVocaVowels.contains(next.phones.first.symbol)) continue;

      final last = curr.phones.last;
      if (curr.lower == 'the' && last.symbol == 'ə') {
        curr.phones = [
          ...curr.phones.sublist(0, curr.phones.length - 1),
          TinyVocaPhone('ɪ', last.stress),
        ];
      } else if (curr.lower == 'to' && last.symbol == 'ə') {
        curr.phones = [
          ...curr.phones.sublist(0, curr.phones.length - 1),
          TinyVocaPhone('ʊ', last.stress),
        ];
      }
    }
  }

  List<TinyVocaPhone> _unstress(List<TinyVocaPhone> phones) => [
    for (final p in phones) TinyVocaPhone(p.symbol, 0),
  ];

  List<TinyVocaPhone> _promote(List<TinyVocaPhone> phones) {
    if (phones.any((p) => p.stress == 1)) return phones;
    var target = phones.lastIndexWhere((p) => p.stress == 2);
    if (target < 0) {
      target = phones.indexWhere((p) => kTinyVocaVowels.contains(p.symbol));
    }
    if (target < 0) return phones;
    return [
      for (var i = 0; i < phones.length; i++)
        TinyVocaPhone(phones[i].symbol, i == target ? 1 : phones[i].stress),
    ];
  }
}

const Map<String, String> _kFunctionWordForms = {
  'the': 'ð ə',
  'a': 'ɐ',
  'an': 'ɐ n',
  'i': 'aɪ',
  'you': 'j uː',
  'he': 'h iː',
  'she': 'ʃ iː',
  'it': 'ɪ t',
  'we': 'w iː',
  'they': 'ð eɪ',
  'me': 'm ˌiː',
  'him': 'h ˌɪ m',
  'her': 'h ɜː',
  'us': 'ˌʌ s',
  'them': 'ð ˌɛ m',
  'my': 'm aɪ',
  'your': 'j ʊɹ',
  'his': 'h ɪ z',
  'its': 'ɪ t s',
  'our': 'ˌaʊ ɚ',
  'their': 'ð ɛɹ',
  'and': 'æ n d',
  'or': 'ɔːɹ',
  'but': 'b ʌ t',
  'of': 'ʌ v',
  'to': 't ə',
  'in': 'ɪ n',
  'on': 'ɑː n',
  'at': 'æ t',
  'for': 'f ɚ',
  'from': 'f ɹ ʌ m',
  'with': 'w ɪ ð',
  'by': 'b aɪ',
  'as': 'æ z',
  'is': 'ɪ z',
  'was': 'w ʌ z',
  'are': 'ɑːɹ',
  'were': 'w ɜː',
  'be': 'b iː',
  'been': 'b ɪ n',
  'have': 'h æ v',
  'has': 'h æ z',
  'had': 'h æ d',
  'do': 'd uː',
  'does': 'd ʌ z',
  'did': 'd ɪ d',
  'will': 'w ɪ l',
  'would': 'w ʊ d',
  'can': 'k æ n',
  'could': 'k ʊ d',
  'that': 'ð æ t',
};

const Map<String, String> _kFunctionWordClass = {
  'the': 'u',
  'a': 'u',
  'an': 'u',
  'i': 'uf',
  'you': 'u',
  'he': 'u',
  'she': 'u',
  'it': 'u',
  'we': 'u',
  'they': 'u',
  'me': 'ss',
  'him': 'ss',
  'her': 'u',
  'us': 'ss',
  'them': 'ss',
  'my': 'uf',
  'your': 'u',
  'his': 'uf',
  'its': 'u',
  'our': 'ss',
  'their': 'u',
  'and': 'u',
  'or': 'u',
  'but': 'u',
  'of': 'uf',
  'to': 'uf',
  'in': 'uf',
  'on': 'uf',
  'at': 'uf',
  'for': 'uf',
  'from': 'uf',
  'with': 'uf',
  'by': 'uf',
  'as': 'u',
  'is': 'ur',
  'was': 'ur',
  'are': 'ur',
  'were': 'ur',
  'be': 'ur',
  'been': 'ur',
  'have': 'ur',
  'has': 'ur',
  'had': 'ur',
  'do': 'ur',
  'does': 'ur',
  'did': 'ur',
  'will': 'ur',
  'would': 'ur',
  'can': 'ur',
  'could': 'ur',
  'that': 'u',
};

String _digitWord(int d) => const [
  'zero',
  'one',
  'two',
  'three',
  'four',
  'five',
  'six',
  'seven',
  'eight',
  'nine',
][d];

List<String> _numberToWords(int n) {
  if (n == 0) return const ['zero'];
  const ones = [
    '',
    'one',
    'two',
    'three',
    'four',
    'five',
    'six',
    'seven',
    'eight',
    'nine',
    'ten',
    'eleven',
    'twelve',
    'thirteen',
    'fourteen',
    'fifteen',
    'sixteen',
    'seventeen',
    'eighteen',
    'nineteen',
  ];
  const tens = [
    '',
    '',
    'twenty',
    'thirty',
    'forty',
    'fifty',
    'sixty',
    'seventy',
    'eighty',
    'ninety',
  ];

  List<String> underThousand(int v) {
    final out = <String>[];
    if (v >= 100) {
      out.add(ones[v ~/ 100]);
      out.add('hundred');
      v %= 100;
    }
    if (v >= 20) {
      out.add(tens[v ~/ 10]);
      if (v % 10 != 0) out.add(ones[v % 10]);
    } else if (v > 0) {
      out.add(ones[v]);
    }
    return out;
  }

  final out = <String>[];
  if (n >= 1000000) {
    out.addAll(underThousand(n ~/ 1000000));
    out.add('million');
    n %= 1000000;
  }
  if (n >= 1000) {
    out.addAll(underThousand(n ~/ 1000));
    out.add('thousand');
    n %= 1000;
  }
  if (n > 0) {
    out.addAll(underThousand(n));
  }
  return out;
}

List<String> _ordinalToWords(int n) {
  if (n == 0) return const ['zeroth'];
  final words = _numberToWords(n);
  final last = words.last;
  const irregular = {
    'one': 'first',
    'two': 'second',
    'three': 'third',
    'five': 'fifth',
    'eight': 'eighth',
    'nine': 'ninth',
    'twelve': 'twelfth',
  };
  if (irregular.containsKey(last)) {
    words[words.length - 1] = irregular[last]!;
  } else if (last.endsWith('y')) {
    words[words.length - 1] = '${last.substring(0, last.length - 1)}ieth';
  } else {
    words[words.length - 1] = '${last}th';
  }
  return words;
}
