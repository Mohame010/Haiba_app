import 'dart:async';

import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/services/word_image_cache_service.dart';
import '../../../../core/widgets/word_image_zoom_viewer.dart';
import '../../../core/theme/app_colors.dart';
import '../../../novels/data/free_dictionary_service.dart';
import '../../../novels/data/novels_repository.dart';
import '../../../novels/domain/novel_entities.dart';
import '../../../novels/presentation/widgets/novel_saved_words_screen.dart';
import '../../../novels/presentation/widgets/word_transcription_view.dart';

enum _TranslationLanguage {
  english('الإنجليزية', 'en', 'EN', TextDirection.ltr),
  arabic('العربية', 'ar', 'AR', TextDirection.rtl),
  german('الألمانية', 'de', 'DE', TextDirection.ltr);

  const _TranslationLanguage(
    this.label,
    this.code,
    this.shortCode,
    this.direction,
  );

  final String label;
  final String code;
  final String shortCode;
  final TextDirection direction;
}

class QuickWordLookupScreen extends StatefulWidget {
  const QuickWordLookupScreen({
    super.key,
    this.compact = false,
    this.initialText,
    this.onClose,
    this.onMove,
  });

  final bool compact;
  final String? initialText;
  final VoidCallback? onClose;
  final ValueChanged<Offset>? onMove;

  static Future<void> showCompact(
    BuildContext context, {
    String? initialText,
  }) => showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: .42),
    builder: (dialogContext) {
      final screen = MediaQuery.sizeOf(dialogContext);
      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: screen.height * .85,
          ),
          child: QuickWordLookupScreen(compact: true, initialText: initialText),
        ),
      );
    },
  );

  @override
  State<QuickWordLookupScreen> createState() => _QuickWordLookupScreenState();
}

class _QuickWordLookupScreenState extends State<QuickWordLookupScreen> {
  static const _quickLookupNovelId = '00000000-0000-0000-0000-000000000000';
  static const _quickLookupTitle = 'القاموس السريع';
  static const _translationDebounceDuration = Duration(milliseconds: 650);

  final _controller = TextEditingController();
  final _sourceFocusNode = FocusNode();
  final _player = AudioPlayer();
  final _novelsRepository = NovelsRepository();
  Timer? _translationDebounce;
  Timer? _copiedResetTimer;

  _TranslationLanguage _sourceLanguage = _TranslationLanguage.english;
  _TranslationLanguage _targetLanguage = _TranslationLanguage.arabic;
  String? _translatedText;
  String? _errorMessage;
  WordResult? _wordResult;
  List<WordPhonetic> _resultVisuals = const [];
  _TranslationLanguage _visualsLanguage = _TranslationLanguage.english;
  final Set<String> _savedVisualKeys = <String>{};
  final Set<String> _savingVisualKeys = <String>{};
  String? _playingSide;
  bool _isTranslating = false;
  bool _isLoadingVisuals = false;
  bool _isSavingToDictionary = false;
  bool _isSavedToDictionary = false;
  bool _isSourceFocused = false;
  bool _copied = false;
  double _swapTurns = 0;
  int _translationRequestId = 0;
  TranscriptionAccent _transcriptionAccent = TranscriptionAccent.uk;

  @override
  void initState() {
    super.initState();
    _sourceFocusNode.addListener(_handleFocusChange);
    unawaited(WordImageCacheService.instance.ensureInitialized());
    final initialText = widget.initialText?.trim() ?? '';
    if (initialText.isNotEmpty) {
      _controller.text = initialText;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onSourceChanged(initialText);
      });
    }
  }

  @override
  void dispose() {
    _translationDebounce?.cancel();
    _copiedResetTimer?.cancel();
    _sourceFocusNode.removeListener(_handleFocusChange);
    _sourceFocusNode.dispose();
    _controller.dispose();
    _player.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (!mounted) return;
    final focused = _sourceFocusNode.hasFocus;
    if (focused != _isSourceFocused) {
      setState(() => _isSourceFocused = focused);
    }
  }

  Future<void> _pasteText() async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clipboard?.text;
    if (text == null || !mounted) return;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _onSourceChanged(text);
  }

  Future<void> _copyTranslation() async {
    final text = _translatedText;
    if (text == null || text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _copiedResetTimer?.cancel();
    setState(() => _copied = true);
    _copiedResetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  void _resetResultState() {
    _translatedText = null;
    _wordResult = null;
    _resultVisuals = const [];
    _savedVisualKeys.clear();
    _savingVisualKeys.clear();
    _errorMessage = null;
    _isTranslating = false;
    _isLoadingVisuals = false;
    _isSavingToDictionary = false;
    _isSavedToDictionary = false;
    _copied = false;
  }

  void _onSourceChanged(String value) {
    _translationDebounce?.cancel();
    final requestId = ++_translationRequestId;
    setState(_resetResultState);

    if (value.trim().isEmpty) return;
    _translationDebounce = Timer(_translationDebounceDuration, () {
      if (!mounted || requestId != _translationRequestId) return;
      _translate(unfocus: false);
    });
  }

  void _setLanguage(bool isSource, _TranslationLanguage language) {
    setState(() {
      if (isSource) {
        final previousSource = _sourceLanguage;
        _sourceLanguage = language;
        if (_targetLanguage == language) _targetLanguage = previousSource;
      } else {
        final previousTarget = _targetLanguage;
        _targetLanguage = language;
        if (_sourceLanguage == language) _sourceLanguage = previousTarget;
      }
      _resetResultState();
    });
    _onSourceChanged(_controller.text);
  }

  void _swapLanguages() {
    _translationDebounce?.cancel();
    ++_translationRequestId;
    final sourceText = _controller.text;
    final translatedText = _translatedText;
    setState(() {
      _swapTurns += 0.5;
      final previousSource = _sourceLanguage;
      _sourceLanguage = _targetLanguage;
      _targetLanguage = previousSource;
      _resetResultState();
      if (translatedText != null && translatedText.isNotEmpty) {
        _controller.text = translatedText;
        _translatedText = sourceText;
      }
    });
    if (translatedText == null || translatedText.isEmpty) {
      _onSourceChanged(_controller.text);
    } else {
      unawaited(
        _loadResultVisuals(
          requestId: _translationRequestId,
          sourceText: _controller.text,
          translatedText: _translatedText ?? '',
        ),
      );
    }
  }

  void _clearSource() {
    _translationDebounce?.cancel();
    ++_translationRequestId;
    _controller.clear();
    setState(_resetResultState);
  }

  Future<void> _translate({bool unfocus = true}) async {
    _translationDebounce?.cancel();
    final text = _controller.text.trim();
    if (text.isEmpty) {
      if (unfocus) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('اكتب نصاً للترجمة')));
      }
      return;
    }

    if (unfocus) FocusScope.of(context).unfocus();
    final requestId = ++_translationRequestId;
    setState(() {
      _resetResultState();
      _isTranslating = true;
      _isLoadingVisuals = true;
    });

    try {
      final result = await FreeDictionaryService.lookupWord(
        word: text,
        fromLang: _sourceLanguage.code,
        toLang: _targetLanguage.code,
      );
      if (!mounted || requestId != _translationRequestId) return;
      setState(() {
        _wordResult = result;
        _translatedText = result.translatedText;
        _isTranslating = false;
      });
      unawaited(
        _loadResultVisuals(
          requestId: requestId,
          sourceText: text,
          translatedText: result.translatedText,
        ),
      );
    } catch (error) {
      if (!mounted || requestId != _translationRequestId) return;
      setState(() {
        _errorMessage = error.toString().replaceFirst('Exception: ', '');
        _isTranslating = false;
        _isLoadingVisuals = false;
      });
    }
  }

  /// Loads visuals once for the translation result panel only, avoiding duplicates.
  Future<void> _loadResultVisuals({
    required int requestId,
    required String sourceText,
    required String translatedText,
  }) async {
    if (sourceText.trim().isEmpty && translatedText.trim().isEmpty) {
      if (mounted && requestId == _translationRequestId) {
        setState(() => _isLoadingVisuals = false);
      }
      return;
    }

    if (mounted && requestId == _translationRequestId) {
      setState(() => _isLoadingVisuals = true);
    }

    try {
      final preferTarget =
          _targetLanguage != _TranslationLanguage.arabic &&
          translatedText.trim().isNotEmpty;
      final primaryText = preferTarget ? translatedText : sourceText;
      final primaryLang = preferTarget ? _targetLanguage : _sourceLanguage;
      final fallbackText = preferTarget ? sourceText : translatedText;
      final fallbackLang = preferTarget ? _sourceLanguage : _targetLanguage;

      var activeLanguage = primaryLang;
      var visuals = await FreeDictionaryService.lookupWordVisuals(
        text: primaryText,
        languageCode: primaryLang.code,
      );
      if (visuals.every((v) => v.imageUrl.isEmpty) &&
          fallbackText.trim().isNotEmpty) {
        final fallbackVisuals = await FreeDictionaryService.lookupWordVisuals(
          text: fallbackText,
          languageCode: fallbackLang.code,
        );
        if (fallbackVisuals.any((v) => v.imageUrl.isNotEmpty)) {
          visuals = fallbackVisuals;
          activeLanguage = fallbackLang;
        }
      }

      final seen = <String>{};
      final uniqueVisuals = <WordPhonetic>[];
      for (final item in visuals) {
        final key = item.word.trim().toLowerCase();
        if (key.isNotEmpty && seen.add(key)) {
          uniqueVisuals.add(item);
        }
      }

      if (!mounted || requestId != _translationRequestId) return;
      setState(() {
        _resultVisuals = uniqueVisuals;
        _visualsLanguage = activeLanguage;
        _isLoadingVisuals = false;
      });
    } catch (_) {
      if (!mounted || requestId != _translationRequestId) return;
      setState(() => _isLoadingVisuals = false);
    }
  }

  ({String word, String arabicMeaning}) _resolveDictionaryPair({
    String? overrideWord,
  }) {
    final source = _controller.text.trim();
    final translated = _translatedText?.trim() ?? '';
    if (overrideWord != null && overrideWord.trim().isNotEmpty) {
      final cleanOverride = overrideWord.trim();
      final isArabicOverride = RegExp(
        r'[\u0600-\u06FF]',
      ).hasMatch(cleanOverride);
      if (isArabicOverride && _sourceLanguage != _TranslationLanguage.arabic) {
        return (word: source, arabicMeaning: cleanOverride);
      }
      return (
        word: cleanOverride,
        arabicMeaning: _targetLanguage == _TranslationLanguage.arabic
            ? translated
            : source,
      );
    }

    if (_sourceLanguage == _TranslationLanguage.arabic &&
        _targetLanguage != _TranslationLanguage.arabic) {
      return (word: translated, arabicMeaning: source);
    }
    return (word: source, arabicMeaning: translated);
  }

  Future<void> _saveToDictionary({WordPhonetic? visualItem}) async {
    final translated = _translatedText?.trim() ?? '';
    final source = _controller.text.trim();
    if (source.isEmpty || translated.isEmpty) return;

    final pair = _resolveDictionaryPair(overrideWord: visualItem?.word);
    if (pair.word.isEmpty || pair.arabicMeaning.isEmpty) return;

    final visualKey = visualItem?.word.trim().toLowerCase();
    if (visualKey != null) {
      if (_savingVisualKeys.contains(visualKey)) return;
      setState(() => _savingVisualKeys.add(visualKey));
    } else {
      if (_isSavingToDictionary) return;
      setState(() => _isSavingToDictionary = true);
    }

    try {
      final imageUrl = visualItem?.imageUrl.isNotEmpty == true
          ? visualItem!.imageUrl
          : _resultVisuals
                .firstWhere(
                  (v) => v.imageUrl.isNotEmpty,
                  orElse: () => const WordPhonetic(word: '', phonetic: ''),
                )
                .imageUrl;

      final phonetic = visualItem?.phonetic.isNotEmpty == true
          ? visualItem!.phonetic
          : (_wordResult?.phonetic ?? '');
      final ukTranscription = visualItem?.ukPhonetic.isNotEmpty == true
          ? visualItem!.ukPhonetic
          : (_wordResult?.ukPhonetic ?? '');
      final usTranscription = visualItem?.usPhonetic.isNotEmpty == true
          ? visualItem!.usPhonetic
          : (_wordResult?.usPhonetic ?? '');

      final novelWord = NovelWord(
        word: pair.word,
        arabicMeaning: pair.arabicMeaning,
        contextMeaning: pair.arabicMeaning,
        transcription: phonetic,
        ukTranscription: ukTranscription,
        usTranscription: usTranscription,
        partOfSpeech: _wordResult?.partOfSpeech,
      );

      await Future.wait([
        _novelsRepository.saveWord(
          novelId: _quickLookupNovelId,
          word: novelWord,
          novelTitle: _quickLookupTitle,
          chapterNumber: 0,
        ),
        if (imageUrl.isNotEmpty)
          WordImageCacheService.instance.cacheWordImage(
            word: pair.word,
            imageUrl: imageUrl,
          ),
      ]);

      if (!mounted) return;
      setState(() {
        if (visualKey != null) {
          _savingVisualKeys.remove(visualKey);
          _savedVisualKeys.add(visualKey);
        } else {
          _isSavingToDictionary = false;
          _isSavedToDictionary = true;
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            imageUrl.isNotEmpty
                ? 'تم حفظ "${pair.word}" مع الصورة في القاموس'
                : 'تم حفظ "${pair.word}" في القاموس',
          ),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (visualKey != null) {
          _savingVisualKeys.remove(visualKey);
        } else {
          _isSavingToDictionary = false;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Bad state: ', '')),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Widget _missingWordImage() => const ColoredBox(
    color: Colors.white,
    child: Center(
      child: Icon(
        Icons.image_not_supported_outlined,
        color: AppColors.textMuted,
        size: 22,
      ),
    ),
  );

  void _openWordImage(WordPhonetic item) {
    final cachedFile = WordImageCacheService.instance.getCachedImageFileSync(
      item.word,
    );
    if (cachedFile == null && item.imageUrl.isEmpty) return;
    unawaited(
      WordImageZoomViewer.open(
        context,
        word: item.word,
        imageFile: cachedFile,
        imageUrl: item.imageUrl,
        subtitle: item.phonetic.isNotEmpty ? item.phonetic : _translatedText,
      ),
    );
  }

  Widget _wordVisualsView({
    required List<WordPhonetic> items,
    required bool isLoading,
  }) {
    if (!isLoading && items.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: [
              AppColors.primary.withValues(alpha: .06),
              AppColors.cardBlue.withValues(alpha: .7),
            ],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.primary.withValues(alpha: .16)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColors.primary, AppColors.primaryDark],
                        ),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(
                        Icons.collections_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'صور ونطق الكلمات',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: .18),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.touch_app_rounded,
                        size: 13,
                        color: AppColors.primary,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'تكبير · نطق · حفظ بالقاموس',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (isLoading)
              Container(
                height: 76,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    ),
                    SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'جارٍ تجهيز الصور والنطق الصوتي...',
                        maxLines: 2,
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              Directionality(
                textDirection: TextDirection.ltr,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const SizedBox(width: 10),
                        _wordVisualCard(items[i]),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _wordVisualCard(WordPhonetic item) {
    final key = item.word.trim().toLowerCase();
    final isSaving = _savingVisualKeys.contains(key);
    final isSaved = _savedVisualKeys.contains(key);
    final playKey = 'visual:$key';
    final isPlaying = _playingSide == playKey;
    final cachedFile = WordImageCacheService.instance.getCachedImageFileSync(
      item.word,
    );
    final hasImage = cachedFile != null || item.imageUrl.isNotEmpty;

    return Container(
      width: 148,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.textPrimary.withValues(alpha: .05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: hasImage,
            label: 'عرض صورة ${item.word} بملء الشاشة',
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                onTap: !hasImage ? null : () => _openWordImage(item),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 132,
                  height: 84,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: !hasImage
                      ? _missingWordImage()
                      : Stack(
                          fit: StackFit.expand,
                          children: [
                            Container(
                              color: Colors.white,
                              padding: const EdgeInsets.all(4),
                              child: cachedFile != null
                                  ? Image.file(
                                      cachedFile,
                                      fit: BoxFit.contain,
                                      filterQuality: FilterQuality.medium,
                                      errorBuilder: (_, _, _) =>
                                          _missingWordImage(),
                                    )
                                  : Image.network(
                                      item.imageUrl,
                                      fit: BoxFit.contain,
                                      filterQuality: FilterQuality.medium,
                                      errorBuilder: (_, _, _) =>
                                          _missingWordImage(),
                                      loadingBuilder:
                                          (
                                            context,
                                            child,
                                            progress,
                                          ) => progress == null
                                          ? child
                                          : const ColoredBox(
                                              color: Colors.white,
                                              child: Center(
                                                child: SizedBox.square(
                                                  dimension: 18,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color:
                                                            AppColors.primary,
                                                      ),
                                                ),
                                              ),
                                            ),
                                    ),
                            ),
                            PositionedDirectional(
                              end: 5,
                              bottom: 5,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: AppColors.textPrimary.withValues(
                                    alpha: .78,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.zoom_in_rounded,
                                        color: Colors.white,
                                        size: 12,
                                      ),
                                      SizedBox(width: 2),
                                      Text(
                                        'تكبير',
                                        style: TextStyle(
                                          fontFamily: 'IBM',
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  item.word,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Tooltip(
                message: 'نطق ${item.word}',
                child: Material(
                  color: AppColors.primary.withValues(alpha: .1),
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: _playingSide != null
                        ? null
                        : () => _playText(
                            playKey,
                            item.word,
                            overrideLanguage: _visualsLanguage,
                          ),
                    customBorder: const CircleBorder(),
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: Center(
                        child: isPlaying
                            ? const SizedBox.square(
                                dimension: 13,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: AppColors.primary,
                                ),
                              )
                            : const Icon(
                                Icons.volume_up_rounded,
                                size: 15,
                                color: AppColors.primary,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (item.ukPhonetic.isNotEmpty ||
              item.usPhonetic.isNotEmpty ||
              item.phonetic.isNotEmpty) ...[
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: WordAccentTranscriptionPills(
                ukPhonetic: item.ukPhonetic,
                usPhonetic: item.usPhonetic,
                fallbackPhonetic: item.phonetic,
                accent: TranscriptionAccent.both,
                compact: true,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Directionality(
            textDirection: TextDirection.rtl,
            child: Material(
              color: isSaved
                  ? AppColors.success.withValues(alpha: .12)
                  : AppColors.primary.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: isSaving
                    ? null
                    : () => _saveToDictionary(visualItem: item),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (isSaving)
                        const SizedBox.square(
                          dimension: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: AppColors.primary,
                          ),
                        )
                      else
                        Icon(
                          isSaved
                              ? Icons.bookmark_added_rounded
                              : Icons.bookmark_add_outlined,
                          size: 14,
                          color: isSaved
                              ? AppColors.success
                              : AppColors.primary,
                        ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          isSaved ? 'تم الحفظ' : 'إضافة للقاموس',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isSaved
                                ? AppColors.success
                                : AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _speechUrl(String text, _TranslationLanguage language) =>
      'https://translate.google.com/translate_tts?ie=UTF-8&client=tw-ob'
      '&tl=${language == _TranslationLanguage.english ? _transcriptionAccent.speechLanguageCode : language.code}'
      '&q=${Uri.encodeComponent(text)}';

  Future<void> _playText(
    String side,
    String text, {
    _TranslationLanguage? overrideLanguage,
  }) async {
    if (_playingSide != null || text.trim().isEmpty) return;
    setState(() => _playingSide = side);

    try {
      final language =
          overrideLanguage ??
          (side == 'source' ? _sourceLanguage : _targetLanguage);
      // Dictionary recordings commonly expose one fixed accent. Generate the
      // English audio from the selected locale so UK and US stay distinct.
      final audioUrl = _speechUrl(text, language);
      await _player.stop();
      await _player.setUrl(audioUrl);
      await _player.play();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر تشغيل النطق: $error')));
      }
    } finally {
      if (mounted) setState(() => _playingSide = null);
    }
  }

  Widget _languageBar() => Container(
    padding: const EdgeInsets.all(6),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.border),
      boxShadow: [
        BoxShadow(
          color: AppColors.textPrimary.withValues(alpha: .04),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Row(
      children: [
        _languagePicker(isSource: true, selected: _sourceLanguage),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Tooltip(
            message: 'تبديل اللغتين',
            child: Material(
              color: AppColors.primary.withValues(alpha: .1),
              shape: const CircleBorder(),
              child: InkWell(
                onTap: _isTranslating ? null : _swapLanguages,
                customBorder: const CircleBorder(),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: AnimatedRotation(
                    turns: _swapTurns,
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.swap_horiz_rounded,
                      size: 21,
                      color: _isTranslating
                          ? AppColors.textMuted
                          : AppColors.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        _languagePicker(isSource: false, selected: _targetLanguage),
      ],
    ),
  );

  Widget _languagePicker({
    required bool isSource,
    required _TranslationLanguage selected,
  }) => Expanded(
    child: Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.cardLight,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<_TranslationLanguage>(
          value: selected,
          isExpanded: true,
          dropdownColor: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: AppColors.textSecondary,
            size: 20,
          ),
          style: const TextStyle(
            fontFamily: 'IBM',
            color: AppColors.textPrimary,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
          selectedItemBuilder: (context) => [
            for (final language in _TranslationLanguage.values)
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      language.shortCode,
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      language.label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
          ],
          items: [
            for (final language in _TranslationLanguage.values)
              DropdownMenuItem(
                value: language,
                child: Row(
                  children: [
                    Text(
                      language.shortCode,
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(language.label),
                  ],
                ),
              ),
          ],
          onChanged: (language) {
            if (!_isTranslating && language != null) {
              _setLanguage(isSource, language);
            }
          },
        ),
      ),
    ),
  );

  Widget _pillActionButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    Color? accentColor,
    Color? backgroundColor,
    bool isLoading = false,
    bool visuallyEnabled = false,
  }) {
    final enabled = visuallyEnabled || onPressed != null;
    final foreground =
        accentColor ?? (enabled ? AppColors.textPrimary : AppColors.textMuted);
    return Material(
      color:
          backgroundColor ??
          AppColors.cardLight.withValues(alpha: enabled ? 1 : .6),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isLoading)
                SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: foreground,
                  ),
                )
              else
                Icon(icon, size: 15, color: foreground),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _audioPillButton({
    required String side,
    required String text,
    required _TranslationLanguage language,
  }) {
    final isPlaying = _playingSide == side;
    final hasText = text.trim().isNotEmpty;
    final enabled = hasText && _playingSide == null;
    final button = _pillActionButton(
      icon: Icons.volume_up_rounded,
      label: isPlaying ? 'جارٍ التشغيل' : 'استمع',
      onPressed: language == _TranslationLanguage.english || !enabled
          ? null
          : () => _playText(side, text),
      accentColor: hasText ? AppColors.primary : AppColors.textMuted,
      backgroundColor: hasText
          ? AppColors.primary.withValues(alpha: .1)
          : AppColors.cardLight,
      isLoading: isPlaying,
      visuallyEnabled: enabled,
    );

    if (language != _TranslationLanguage.english) {
      return Tooltip(message: 'استمع إلى ${language.label}', child: button);
    }

    return Tooltip(
      message: 'اختر اللهجة ثم استمع',
      child: PopupMenuButton<TranscriptionAccent>(
        enabled: enabled,
        initialValue: _transcriptionAccent,
        tooltip: 'اختيار اللهجة الإنجليزية',
        onSelected: (accent) {
          setState(() => _transcriptionAccent = accent);
          unawaited(_playText(side, text));
        },
        itemBuilder: (_) => const [
          PopupMenuItem(
            value: TranscriptionAccent.uk,
            child: Text('بريطاني (UK)'),
          ),
          PopupMenuItem(
            value: TranscriptionAccent.us,
            child: Text('أمريكي (US)'),
          ),
        ],
        child: button,
      ),
    );
  }

  String _textStats(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '';
    final words = trimmed
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    return '$words ${words == 1 ? 'كلمة' : 'كلمات'}  ·  ${trimmed.length} حرف';
  }

  Widget _inputPanel() {
    final hasText = _controller.text.isNotEmpty;
    final stats = _textStats(_controller.text);
    final phonetic = _wordResult?.phonetic ?? '';

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: _isSourceFocused
              ? AppColors.primary.withValues(alpha: .65)
              : AppColors.border,
          width: _isSourceFocused ? 1.4 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: _isSourceFocused
                ? AppColors.primary.withValues(alpha: .12)
                : AppColors.textPrimary.withValues(alpha: .04),
            blurRadius: _isSourceFocused ? 18 : 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'النص الأصلي (${_sourceLanguage.label})',
                  style: const TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              _pillActionButton(
                icon: Icons.content_paste_rounded,
                label: 'لصق',
                onPressed: _isTranslating ? null : _pasteText,
                accentColor: AppColors.primary,
                backgroundColor: AppColors.primary.withValues(alpha: .09),
              ),
              if (hasText) ...[
                const SizedBox(width: 6),
                _pillActionButton(
                  icon: Icons.close_rounded,
                  label: 'مسح',
                  onPressed: _isTranslating ? null : _clearSource,
                  accentColor: AppColors.textSecondary,
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            focusNode: _sourceFocusNode,
            minLines: 3,
            maxLines: 7,
            textDirection: _sourceLanguage.direction,
            textAlign: _sourceLanguage.direction == TextDirection.rtl
                ? TextAlign.right
                : TextAlign.left,
            textInputAction: TextInputAction.newline,
            onChanged: _onSourceChanged,
            onSubmitted: (_) => _translate(),
            style: const TextStyle(
              fontFamily: 'IBM',
              fontSize: 18,
              height: 1.6,
              color: AppColors.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: 'اكتب كلمة أو جملة للترجمة...',
              hintStyle: const TextStyle(
                fontFamily: 'IBM',
                fontSize: 15.5,
                color: AppColors.textMuted,
              ),
              filled: true,
              fillColor: AppColors.background,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _audioPillButton(
                    side: 'source',
                    text: _controller.text,
                    language: _sourceLanguage,
                  ),
                  if ((_wordResult?.ukPhonetic.isNotEmpty ?? false) ||
                      (_wordResult?.usPhonetic.isNotEmpty ?? false) ||
                      (phonetic.isNotEmpty && phonetic != 'غير متوفر')) ...[
                    const SizedBox(width: 8),
                    WordAccentTranscriptionPills(
                      ukPhonetic: _wordResult?.ukPhonetic ?? '',
                      usPhonetic: _wordResult?.usPhonetic ?? '',
                      fallbackPhonetic: phonetic,
                      accent: TranscriptionAccent.both,
                    ),
                  ],
                ],
              ),
              if (stats.isNotEmpty)
                Text(
                  stats,
                  style: const TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _meaningsSection(List<WordMeaning> meanings) {
    if (meanings.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.menu_book_rounded,
                  size: 15,
                  color: AppColors.primary,
                ),
                SizedBox(width: 6),
                Text(
                  'معانٍ إضافية',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < meanings.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    meanings[i].partOfSpeech,
                    style: const TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final item in meanings[i].translations.take(8))
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            item,
                            style: const TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _translationPanel() {
    final hasTranslation = _translatedText?.isNotEmpty ?? false;
    final pos = _wordResult?.partOfSpeech.trim() ?? '';
    final meanings = _wordResult?.meanings ?? const <WordMeaning>[];

    return Container(
      constraints: const BoxConstraints(minHeight: 190),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: hasTranslation
              ? AppColors.primary.withValues(alpha: .32)
              : AppColors.border,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.textPrimary.withValues(alpha: .04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: hasTranslation
                          ? AppColors.success
                          : AppColors.textMuted,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'الترجمة إلى ${_targetLanguage.label}',
                    style: const TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (pos.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        pos,
                        style: const TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (hasTranslation)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _pillActionButton(
                      icon: _isSavedToDictionary
                          ? Icons.bookmark_added_rounded
                          : Icons.bookmark_add_outlined,
                      label: _isSavedToDictionary
                          ? 'في القاموس'
                          : 'إضافة للقاموس',
                      onPressed: _isSavingToDictionary
                          ? null
                          : () => _saveToDictionary(),
                      accentColor: _isSavedToDictionary
                          ? AppColors.success
                          : AppColors.primary,
                      backgroundColor: _isSavedToDictionary
                          ? AppColors.success.withValues(alpha: .12)
                          : AppColors.primary.withValues(alpha: .1),
                      isLoading: _isSavingToDictionary,
                    ),
                    _pillActionButton(
                      icon: _copied ? Icons.check_rounded : Icons.copy_rounded,
                      label: _copied ? 'تم النسخ' : 'نسخ',
                      onPressed: _copyTranslation,
                      accentColor: _copied
                          ? AppColors.success
                          : AppColors.textPrimary,
                      backgroundColor: _copied
                          ? AppColors.success.withValues(alpha: .12)
                          : AppColors.cardLight,
                    ),
                    _audioPillButton(
                      side: 'target',
                      text: _translatedText!,
                      language: _targetLanguage,
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: _buildTranslationBody(meanings),
          ),
        ],
      ),
    );
  }

  Widget _featureHighlightChip(IconData icon, String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: AppColors.primary),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'IBM',
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    ),
  );

  Widget _buildTranslationBody(List<WordMeaning> meanings) {
    if (_isTranslating) {
      return Container(
        key: const ValueKey('loading'),
        height: 132,
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox.square(
              dimension: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: AppColors.primary,
              ),
            ),
            SizedBox(height: 12),
            Text(
              'جارٍ الترجمة والبحث...',
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Container(
        key: const ValueKey('error'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        decoration: BoxDecoration(
          color: AppColors.error.withValues(alpha: .06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.error.withValues(alpha: .25)),
        ),
        child: Column(
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: AppColors.error,
              size: 28,
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'IBM',
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.error,
              ),
            ),
            const SizedBox(height: 12),
            _pillActionButton(
              icon: Icons.refresh_rounded,
              label: 'إعادة المحاولة',
              onPressed: () => _translate(unfocus: false),
              accentColor: AppColors.primary,
              backgroundColor: Colors.white,
            ),
          ],
        ),
      );
    }

    if (_translatedText?.isNotEmpty ?? false) {
      return Column(
        key: ValueKey('result:${_translatedText!}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Directionality(
              textDirection: _targetLanguage.direction,
              child: SelectableText(
                _translatedText!,
                textAlign: _targetLanguage.direction == TextDirection.rtl
                    ? TextAlign.right
                    : TextAlign.left,
                style: const TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  height: 1.65,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
          _meaningsSection(meanings),
          _wordVisualsView(items: _resultVisuals, isLoading: _isLoadingVisuals),
        ],
      );
    }

    return Container(
      key: const ValueKey('empty'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: .1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.translate_rounded,
              size: 22,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'ستظهر الترجمة الفورية هنا',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'اكتب أي كلمة لاكتشاف معناها وصورتها ونطقها وحفظها في قاموسك',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _featureHighlightChip(Icons.collections_rounded, 'صور توضيحية'),
              _featureHighlightChip(Icons.volume_up_rounded, 'نطق صوتي'),
              _featureHighlightChip(
                Icons.collections_bookmark_rounded,
                'حفظ في القاموس',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _translateButton() {
    final canTranslate = _controller.text.trim().isNotEmpty && !_isTranslating;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: canTranslate
            ? const LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: [AppColors.primary, AppColors.primaryDark],
              )
            : null,
        color: canTranslate ? null : AppColors.border,
        borderRadius: BorderRadius.circular(16),
        boxShadow: canTranslate
            ? [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: .28),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _isTranslating ? null : _translate,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 15),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_isTranslating)
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                else
                  Icon(
                    Icons.translate_rounded,
                    size: 20,
                    color: canTranslate
                        ? Colors.white
                        : AppColors.textSecondary,
                  ),
                const SizedBox(width: 8),
                Text(
                  _isTranslating ? 'جارٍ الترجمة...' : 'ترجم النص',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: canTranslate
                        ? Colors.white
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _openDictionaryButton() => Tooltip(
    message: 'القاموس المحفوظ',
    child: Material(
      color: AppColors.primary.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: () => unawaited(NovelSavedWordsScreen.open(context)),
        borderRadius: BorderRadius.circular(12),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.collections_bookmark_rounded,
                size: 16,
                color: AppColors.primary,
              ),
              SizedBox(width: 5),
              Text(
                'القاموس',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _content() => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(16, widget.compact ? 12 : 14, 16, 20),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _languageBar(),
            const SizedBox(height: 12),
            _inputPanel(),
            const SizedBox(height: 12),
            _translationPanel(),
            const SizedBox(height: 16),
            _translateButton(),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final content = Directionality(
      textDirection: TextDirection.rtl,
      child: widget.compact
          ? Container(
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: AppColors.border),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.textPrimary.withValues(alpha: .18),
                    blurRadius: 32,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(
                color: Colors.transparent,
                child: Column(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: widget.onMove == null
                          ? null
                          : (details) => widget.onMove!(details.delta),
                      child: MouseRegion(
                        cursor: widget.onMove == null
                            ? MouseCursor.defer
                            : SystemMouseCursors.move,
                        child: Container(
                          color: AppColors.surface,
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            18,
                            12,
                            10,
                            12,
                          ),
                          child: Row(
                            children: [
                              if (widget.onMove != null) ...[
                                const Icon(
                                  Icons.drag_indicator_rounded,
                                  color: AppColors.textMuted,
                                  size: 20,
                                ),
                                const SizedBox(width: 6),
                              ],
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      AppColors.primary,
                                      AppColors.primaryDark,
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.translate_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'ترجمة سريعة',
                                      style: TextStyle(
                                        color: AppColors.textPrimary,
                                        fontFamily: 'IBM',
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      widget.onMove != null
                                          ? 'اسحب النافذة من هنا لتحريكها'
                                          : 'ترجمة فورية ونطق مع صور توضيحية',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontFamily: 'IBM',
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              _openDictionaryButton(),
                              const SizedBox(width: 8),
                              Material(
                                color: AppColors.cardLight,
                                shape: const CircleBorder(),
                                child: IconButton(
                                  tooltip: 'إغلاق',
                                  onPressed:
                                      widget.onClose ??
                                      () => Navigator.of(context).pop(),
                                  color: AppColors.textSecondary,
                                  iconSize: 19,
                                  constraints: const BoxConstraints.tightFor(
                                    width: 36,
                                    height: 36,
                                  ),
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Divider(color: AppColors.border, height: 1),
                    Expanded(child: _content()),
                  ],
                ),
              ),
            )
          : Scaffold(
              backgroundColor: AppColors.background,
              appBar: AppBar(
                backgroundColor: AppColors.surface,
                foregroundColor: AppColors.textPrimary,
                elevation: 0,
                scrolledUnderElevation: 0,
                centerTitle: false,
                titleSpacing: 8,
                title: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [AppColors.primary, AppColors.primaryDark],
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.translate_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'ترجمة النص',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 12),
                    child: Center(child: _openDictionaryButton()),
                  ),
                ],
                bottom: const PreferredSize(
                  preferredSize: Size.fromHeight(1),
                  child: Divider(color: AppColors.border, height: 1),
                ),
              ),
              body: SafeArea(child: _content()),
            ),
    );
    return content;
  }
}
