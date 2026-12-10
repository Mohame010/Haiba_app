/// Symbol inventory, token IDs, and ARPABET-to-IPA conversion for `tiny-voca-english`.
///
/// Mirrors `dizione/symbols.py` and `onnx/model.json` so token IDs and stress
/// levels match the trained ONNX model.
library;

const int kTinyVocaPadId = 0;
const int kTinyVocaBosId = 1;
const int kTinyVocaEosId = 2;
const int kTinyVocaSpId = 3;
const int kTinyVocaUnkId = 4;

const List<String> kTinyVocaSymbols = [
  '<pad>',
  '<bos>',
  '<eos>',
  '<sp>',
  '<unk>',
  ',',
  '.',
  '?',
  '!',
  ';',
  ':',
  '"',
  "'",
  '(',
  ')',
  '—',
  '…',
  'p',
  'b',
  't',
  'd',
  'k',
  'ɡ',
  'f',
  'v',
  'θ',
  'ð',
  's',
  'z',
  'ʃ',
  'ʒ',
  'h',
  'm',
  'n',
  'ŋ',
  'l',
  'ɹ',
  'j',
  'w',
  'tʃ',
  'dʒ',
  'ɾ',
  'ʔ',
  'ə',
  'ɐ',
  'ɚ',
  'ᵻ',
  'ɪ',
  'i',
  'iː',
  'ɛ',
  'æ',
  'ʌ',
  'ɑː',
  'ɔ',
  'ɔː',
  'ʊ',
  'uː',
  'ɜː',
  'eɪ',
  'aɪ',
  'ɔɪ',
  'oʊ',
  'aʊ',
  'iə',
  'oː',
  'ɑːɹ',
  'ɔːɹ',
  'oːɹ',
  'ɪɹ',
  'ɛɹ',
  'ʊɹ',
  'aɪɚ',
  'aɪə',
  'əl',
  'n̩',
];

final Map<String, int> kTinyVocaSymbolToId = {
  for (var i = 0; i < kTinyVocaSymbols.length; i++) kTinyVocaSymbols[i]: i,
};

const Set<String> kTinyVocaPunctuation = {
  ',',
  '.',
  '?',
  '!',
  ';',
  ':',
  '"',
  "'",
  '(',
  ')',
  '—',
  '…',
};

const Set<String> kTinyVocaVowels = {
  'ə',
  'ɐ',
  'ɚ',
  'ᵻ',
  'ɪ',
  'i',
  'iː',
  'ɛ',
  'æ',
  'ʌ',
  'ɑː',
  'ɔ',
  'ɔː',
  'ʊ',
  'uː',
  'ɜː',
  'eɪ',
  'aɪ',
  'ɔɪ',
  'oʊ',
  'aʊ',
  'iə',
  'oː',
  'ɑːɹ',
  'ɔːɹ',
  'oːɹ',
  'ɪɹ',
  'ɛɹ',
  'ʊɹ',
  'aɪɚ',
  'aɪə',
  'əl',
  'n̩',
};

final Set<String> kTinyVocaPhones = kTinyVocaSymbols.skip(17).toSet();

class TinyVocaPhone {
  const TinyVocaPhone(this.symbol, this.stress);

  final String symbol;
  final int stress;
}

class TinyVocaWordSpan {
  const TinyVocaWordSpan({
    required this.word,
    required this.sourceStart,
    required this.sourceEnd,
    required this.tokenStart,
    required this.tokenEnd,
  });

  final String word;
  final int sourceStart;
  final int sourceEnd;
  final int tokenStart;
  final int tokenEnd;
}

class TinyVocaTokenizedUtterance {
  const TinyVocaTokenizedUtterance({
    required this.ids,
    required this.stress,
    required this.wordSpans,
  });

  final List<int> ids;
  final List<int> stress;
  final List<TinyVocaWordSpan> wordSpans;
}

/// Parses a space-separated IPA string from `lexicon.tsv` (e.g. `"h ə l ˈoʊ"`).
List<TinyVocaPhone> parseTinyVocaLexiconPhones(String text) {
  final result = <TinyVocaPhone>[];
  for (final raw in text.split(' ')) {
    if (raw.isEmpty) continue;
    var stress = 0;
    var phone = raw;
    if (raw.startsWith('ˈ')) {
      stress = 1;
      phone = raw.substring(1);
    } else if (raw.startsWith('ˌ')) {
      stress = 2;
      phone = raw.substring(1);
    }
    if (kTinyVocaPhones.contains(phone)) {
      result.add(TinyVocaPhone(phone, stress));
    }
  }
  return result;
}

const Map<String, String> _kArpaConsonants = {
  'B': 'b',
  'CH': 'tʃ',
  'D': 'd',
  'DH': 'ð',
  'F': 'f',
  'G': 'ɡ',
  'HH': 'h',
  'JH': 'dʒ',
  'K': 'k',
  'L': 'l',
  'M': 'm',
  'N': 'n',
  'NG': 'ŋ',
  'P': 'p',
  'R': 'ɹ',
  'S': 's',
  'SH': 'ʃ',
  'T': 't',
  'TH': 'θ',
  'V': 'v',
  'W': 'w',
  'Y': 'j',
  'Z': 'z',
  'ZH': 'ʒ',
};

const Map<String, String> _kArpaVowels = {
  'AA': 'ɑː',
  'AE': 'æ',
  'AH': 'ʌ',
  'AO': 'ɔː',
  'AW': 'aʊ',
  'AY': 'aɪ',
  'EH': 'ɛ',
  'ER': 'ɜː',
  'EY': 'eɪ',
  'IH': 'ɪ',
  'IY': 'iː',
  'OW': 'oʊ',
  'OY': 'ɔɪ',
  'UH': 'ʊ',
  'UW': 'uː',
};

/// Converts ARPABET symbols (e.g. `['HH', 'AH0', 'L', 'OW1']`) from the G2P
/// model into `tiny-voca` IPA phones with stress.
List<TinyVocaPhone> convertArpabetToTinyVocaPhones(List<String> arpabet) {
  final result = <TinyVocaPhone>[];
  for (var i = 0; i < arpabet.length; i++) {
    final symbol = arpabet[i];
    if (symbol.isEmpty) continue;
    final lastChar = symbol.codeUnitAt(symbol.length - 1);
    final hasStress = lastChar >= 48 && lastChar <= 50; // '0'..'2'
    final base = hasStress ? symbol.substring(0, symbol.length - 1) : symbol;
    final stress = hasStress ? lastChar - 48 : 0;

    final consonant = _kArpaConsonants[base];
    if (consonant != null) {
      result.add(TinyVocaPhone(consonant, 0));
      continue;
    }

    // Handle r-colored vowels when followed by R.
    final nextBase = i + 1 < arpabet.length ? arpabet[i + 1] : null;
    if (nextBase == 'R') {
      final rColored = switch (base) {
        'AA' => 'ɑːɹ',
        'AO' => 'ɔːɹ',
        'EH' => 'ɛɹ',
        'IH' => 'ɪɹ',
        'UH' => 'ʊɹ',
        _ => null,
      };
      if (rColored != null) {
        result.add(TinyVocaPhone(rColored, stress));
        i++; // consume R
        continue;
      }
    }

    if (base == 'AH' && stress == 0) {
      result.add(const TinyVocaPhone('ə', 0));
    } else if (base == 'ER' && stress == 0) {
      result.add(const TinyVocaPhone('ɚ', 0));
    } else {
      final vowel = _kArpaVowels[base];
      if (vowel != null) {
        result.add(TinyVocaPhone(vowel, stress));
      }
    }
  }
  return result;
}
