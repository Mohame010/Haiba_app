import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../data/free_dictionary_service.dart';

enum TranscriptionAccent {
  both('الكل (UK + US)'),
  uk('بريطاني UK'),
  us('أمريكي US');

  const TranscriptionAccent(this.label);
  final String label;
}

extension TranscriptionAccentSpeechLanguage on TranscriptionAccent {
  /// Google TTS locale matching the accent selected by the learner.
  /// `both` is display-only, so its audio fallback is US English.
  String get speechLanguageCode => switch (this) {
    TranscriptionAccent.uk => 'en-GB',
    TranscriptionAccent.us || TranscriptionAccent.both => 'en-US',
  };
}

/// Displays UK and US IPA transcriptions for a single word.
class WordAccentTranscriptionPills extends StatelessWidget {
  const WordAccentTranscriptionPills({
    super.key,
    required this.ukPhonetic,
    required this.usPhonetic,
    this.fallbackPhonetic = '',
    this.accent = TranscriptionAccent.both,
    this.compact = false,
  });

  final String ukPhonetic;
  final String usPhonetic;
  final String fallbackPhonetic;
  final TranscriptionAccent accent;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cleanUk = ukPhonetic.trim();
    final cleanUs = usPhonetic.trim();
    final cleanFallback =
        fallbackPhonetic.trim() == 'غير متوفر' ||
            fallbackPhonetic.trim() == 'غير متاح'
        ? ''
        : fallbackPhonetic.trim();

    final showUk =
        accent == TranscriptionAccent.both || accent == TranscriptionAccent.uk;
    final showUs =
        accent == TranscriptionAccent.both || accent == TranscriptionAccent.us;

    final pills = <Widget>[];
    if (showUk && cleanUk.isNotEmpty) {
      pills.add(_accentPill('UK', cleanUk, const Color(0xFF1D4ED8)));
    }
    if (showUs && cleanUs.isNotEmpty) {
      pills.add(_accentPill('US', cleanUs, const Color(0xFFB91C1C)));
    }
    if (pills.isEmpty && cleanFallback.isNotEmpty) {
      pills.add(
        _accentPill(
          accent == TranscriptionAccent.uk
              ? 'UK'
              : (accent == TranscriptionAccent.us ? 'US' : 'IPA'),
          cleanFallback,
          AppColors.primary,
        ),
      );
    }

    if (pills.isEmpty) return const SizedBox.shrink();

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Wrap(spacing: 6, runSpacing: 6, children: pills),
    );
  }

  Widget _accentPill(String tag, String ipa, Color color) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: compact ? 7 : 9,
      vertical: compact ? 3 : 4,
    ),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: .22)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .15),
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            tag,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: compact ? 9.5 : 10.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            ipa,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: compact ? 11 : 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Renders UK/US accent selector and word-by-word transcriptions for a word or sentence.
class WordOrSentenceTranscriptionSection extends StatefulWidget {
  const WordOrSentenceTranscriptionSection({
    super.key,
    required this.text,
    this.ukPhonetic = '',
    this.usPhonetic = '',
    this.fallbackPhonetic = '',
    this.initialAccent = TranscriptionAccent.both,
    this.onAccentChanged,
  });

  final String text;
  final String ukPhonetic;
  final String usPhonetic;
  final String fallbackPhonetic;
  final TranscriptionAccent initialAccent;
  final ValueChanged<TranscriptionAccent>? onAccentChanged;

  @override
  State<WordOrSentenceTranscriptionSection> createState() =>
      _WordOrSentenceTranscriptionSectionState();
}

class _WordOrSentenceTranscriptionSectionState
    extends State<WordOrSentenceTranscriptionSection> {
  late TranscriptionAccent _accent;
  List<WordPhonetic> _wordPhonetics = const [];
  bool _isLoading = false;

  bool get _isSentence => extractEnglishWords(widget.text).length > 1;

  @override
  void initState() {
    super.initState();
    _accent = widget.initialAccent;
    _loadIfNeeded();
  }

  @override
  void didUpdateWidget(covariant WordOrSentenceTranscriptionSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _loadIfNeeded();
    }
  }

  Future<void> _loadIfNeeded() async {
    final words = extractEnglishWords(widget.text);
    if (words.isEmpty) {
      setState(() {
        _wordPhonetics = const [];
        _isLoading = false;
      });
      return;
    }

    final needsSingleEnrichment =
        words.length == 1 &&
        (widget.ukPhonetic.trim().isEmpty || widget.usPhonetic.trim().isEmpty);

    if (words.length == 1 && !needsSingleEnrichment) {
      setState(() {
        _wordPhonetics = [
          WordPhonetic(
            word: words.first,
            phonetic: widget.fallbackPhonetic,
            ukPhonetic: widget.ukPhonetic,
            usPhonetic: widget.usPhonetic,
          ),
        ];
        _isLoading = false;
      });
      return;
    }

    setState(() => _isLoading = true);
    final results = await FreeDictionaryService.lookupEnglishPhonetics(
      widget.text,
    );
    if (!mounted) return;
    setState(() {
      _wordPhonetics = results;
      _isLoading = false;
    });
  }

  void _selectAccent(TranscriptionAccent next) {
    if (_accent == next) return;
    setState(() => _accent = next);
    widget.onAccentChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final words = extractEnglishWords(widget.text);
    if (words.isEmpty) return const SizedBox.shrink();

    final singleItem = _wordPhonetics.isNotEmpty ? _wordPhonetics.first : null;
    final effectiveUk = (singleItem?.ukPhonetic.isNotEmpty ?? false)
        ? singleItem!.ukPhonetic
        : widget.ukPhonetic;
    final effectiveUs = (singleItem?.usPhonetic.isNotEmpty ?? false)
        ? singleItem!.usPhonetic
        : widget.usPhonetic;
    final effectiveFallback = (singleItem?.phonetic.isNotEmpty ?? false)
        ? singleItem!.phonetic
        : widget.fallbackPhonetic;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              Text(
                _isSentence ? 'النطق الصوتي للكلمات:' : 'النطق الصوتي:',
                style: const TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF475569),
                ),
              ),
              TranscriptionAccentSelector(
                selected: _accent,
                onSelected: _selectAccent,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text(
                    'جارٍ جلب النطق الصوتي...',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 11.5,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            )
          else if (!_isSentence)
            WordAccentTranscriptionPills(
              ukPhonetic: effectiveUk,
              usPhonetic: effectiveUs,
              fallbackPhonetic: effectiveFallback,
              accent: _accent,
            )
          else
            Directionality(
              textDirection: TextDirection.ltr,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in _wordPhonetics)
                    _SentenceWordTranscriptionChip(item: item, accent: _accent),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class TranscriptionAccentSelector extends StatelessWidget {
  const TranscriptionAccentSelector({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final TranscriptionAccent selected;
  final ValueChanged<TranscriptionAccent> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 4,
      children: [
        for (final option in TranscriptionAccent.values)
          InkWell(
            onTap: () => onSelected(option),
            borderRadius: BorderRadius.circular(8),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: selected == option ? AppColors.primary : Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected == option
                      ? AppColors.primary
                      : const Color(0xFFCBD5E1),
                ),
              ),
              child: Text(
                switch (option) {
                  TranscriptionAccent.both => 'UK & US',
                  TranscriptionAccent.uk => 'بريطاني',
                  TranscriptionAccent.us => 'أمريكي',
                },
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: selected == option
                      ? Colors.white
                      : const Color(0xFF475569),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SentenceWordTranscriptionChip extends StatelessWidget {
  const _SentenceWordTranscriptionChip({
    required this.item,
    required this.accent,
  });

  final WordPhonetic item;
  final TranscriptionAccent accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            item.word,
            style: const TextStyle(
              fontFamily: 'IBM',
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          WordAccentTranscriptionPills(
            ukPhonetic: item.ukPhonetic,
            usPhonetic: item.usPhonetic,
            fallbackPhonetic: item.phonetic,
            accent: accent,
            compact: true,
          ),
        ],
      ),
    );
  }
}
