import 'package:material_ui/material_ui.dart';

import '../../../core/services/feature_quota_service.dart';
import '../../../core/services/word_reason_cache_service.dart';
import '../../../core/widgets/subscription_limit_hint.dart';
import '../../study/data/ai_assistant_service.dart';
import '../../novels/presentation/widgets/novel_subscription_sheet.dart';

/// Displays "لماذا جاءت الكلمة هنا؟" (or contextual sentence analysis for phrases)
/// with monthly free quota tracking and subscription hint.
class WordReasonContextCard extends StatefulWidget {
  const WordReasonContextCard({
    super.key,
    required this.queryText,
    this.sentenceContext = '',
    this.preloadedMeaning,
    this.fromLang = 'en',
    this.toLang = 'ar',
    this.onOpenAssistant,
    this.title,
  });

  final String queryText;
  final String sentenceContext;
  final String? preloadedMeaning;
  final String fromLang;
  final String toLang;
  final Future<void> Function(String answer)? onOpenAssistant;
  final String? title;

  @override
  State<WordReasonContextCard> createState() => _WordReasonContextCardState();
}

class _WordReasonContextCardState extends State<WordReasonContextCard> {
  Future<
    ({
      String title,
      String body,
      String englishBody,
      FeatureQuotaSnapshot quota,
    })
  >?
  _future;
  FeatureQuotaSnapshot? _quotaSnapshot;
  String _cleanQuery = '';
  bool _requiresExplicitRequest = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant WordReasonContextCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.queryText != widget.queryText ||
        oldWidget.sentenceContext != widget.sentenceContext ||
        oldWidget.preloadedMeaning != widget.preloadedMeaning ||
        oldWidget.fromLang != widget.fromLang ||
        oldWidget.toLang != widget.toLang) {
      _load();
    }
  }

  void _load() {
    _cleanQuery = widget.queryText.trim();
    if (_cleanQuery.isEmpty) {
      _future = null;
      return;
    }
    _future = null;
    _requiresExplicitRequest = false;
    _loadAccordingToQuota(_cleanQuery);
  }

  Future<void> _loadAccordingToQuota(String clean) async {
    final cache = WordReasonCacheService.instance;
    final cacheKey = cache.key(
      word: clean,
      sentence: widget.sentenceContext,
      preloadedMeaning: widget.preloadedMeaning,
    );
    final cached = await cache.get(cacheKey);
    if (!mounted || clean != _cleanQuery) return;
    if (cached != null) {
      _future = _fetchWithCache(clean);
      setState(() {});
      return;
    }

    final quota = await FeatureQuotaService.instance.getStatus(
      LimitedFeature.wordReason,
    );
    if (!mounted || clean != _cleanQuery) return;
    _quotaSnapshot = quota;
    // Free users can discover the feature automatically for their first
    // three uses. Subscribers, and free users after those uses, explicitly
    // start the request so opening a word never spends a request by itself.
    if (quota.hasSubscription || quota.used >= 3) {
      _requiresExplicitRequest = true;
      setState(() {});
      return;
    }
    _future = _fetchWithCache(clean);
    setState(() {});
  }

  void _startExplicitRequest() {
    if (_cleanQuery.isEmpty || _future != null) return;
    setState(() {
      _requiresExplicitRequest = false;
      _future = _fetchWithCache(_cleanQuery);
    });
  }

  Future<
    ({
      String title,
      String body,
      String englishBody,
      FeatureQuotaSnapshot quota,
    })
  >
  _fetchWithCache(String clean) async {
    final cache = WordReasonCacheService.instance;
    final cacheKey = cache.key(
      word: clean,
      sentence: widget.sentenceContext,
      preloadedMeaning: widget.preloadedMeaning,
    );
    final cached = await cache.get(cacheKey);
    if (cached != null) {
      final quota = await FeatureQuotaService.instance.getStatus(
        LimitedFeature.wordReason,
      );
      return (
        title: 'لماذا جاءت الكلمة هنا؟',
        body: cached,
        englishBody: '',
        quota: quota,
      );
    }
    return cache
        .getOrLoad(cacheKey, () async {
          final result = await _fetchWithQuota(clean);
          return result.body.trim().isEmpty ? null : result.body;
        })
        .then((answer) async {
          final quota = await FeatureQuotaService.instance.getStatus(
            LimitedFeature.wordReason,
          );
          return (
            title: 'لماذا جاءت الكلمة هنا؟',
            body: answer ?? '',
            englishBody: '',
            quota: quota,
          );
        });
  }

  Future<
    ({
      String title,
      String body,
      String englishBody,
      FeatureQuotaSnapshot quota,
    })
  >
  _fetchWithQuota(String clean) async {
    final quota = await FeatureQuotaService.instance.consume(
      LimitedFeature.wordReason,
    );
    if (mounted) {
      setState(() => _quotaSnapshot = quota);
    }
    if (!quota.allowed) {
      return (
        title: 'لماذا جاءت الكلمة هنا؟',
        body: '',
        englishBody: '',
        quota: quota,
      );
    }

    final context = widget.sentenceContext.trim().isNotEmpty
        ? widget.sentenceContext.trim()
        : clean;
    final prompt =
        '''Explain the meaning of "$clean" in this sentence to an Egyptian student.
Start with the word's meaning here in simple, natural Egyptian colloquial Arabic, then explain how the surrounding sentence makes that meaning fit. If the word has several meanings, clearly distinguish the meaning here from its common meaning. When useful, briefly explain the word's role in the sentence or give a tiny everyday example.
Keep the explanation friendly, direct, and easy for a school student. Use Egyptian Arabic rather than formal Arabic, and keep any necessary English term with a simple explanation. Be specific to the sentence; do not give a generic dictionary definition alone. Do not use markdown or mention a name/place unless that is relevant.
Sentence: $context
Common meaning if known: ${widget.preloadedMeaning ?? ''}''';
    final session = AiAssistantService();
    String answer;
    try {
      answer = await session.ask(prompt, context);
    } finally {
      await session.close();
    }

    /*if (isPhrase) {
      final explanation = await service.explainSentenceContext(
        sentence: clean,
        from: widget.fromLang,
        to: widget.toLang,
      );
      final englishExplanation = widget.fromLang.toLowerCase() == 'en'
          ? clean
          : await service.explainSentenceContext(
              sentence: clean,
              from: widget.fromLang,
              to: 'en',
            );
      return (
        title: 'معنى العبارة في السياق',
        body: explanation,
        englishBody: englishExplanation,
        quota: quota,
      );
    }

    final ctx = widget.sentenceContext.trim().isNotEmpty
        ? widget.sentenceContext
        : clean;
    final info = await service.lookupWordWithReason(
      word: clean,
      sentence: ctx,
      preloadedMeaning: widget.preloadedMeaning,
    );*/
    return (
      title: 'لماذا جاءت الكلمة هنا؟',
      body: answer.trim(),
      englishBody: '',
      quota: quota,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_future == null && !_requiresExplicitRequest) {
      return const SizedBox.shrink();
    }

    return FutureBuilder<
      ({
        String title,
        String body,
        String englishBody,
        FeatureQuotaSnapshot quota,
      })
    >(
      future: _future,
      builder: (context, snapshot) {
        final isLoading =
            _future != null && snapshot.connectionState != ConnectionState.done;
        final data = snapshot.data;
        final activeQuota = data?.quota ?? _quotaSnapshot;
        final exhausted = data != null && !data.quota.allowed;

        if (!isLoading &&
            !exhausted &&
            !_requiresExplicitRequest &&
            (data == null ||
                (data.body.trim().isEmpty &&
                    data.englishBody.trim().isEmpty))) {
          return const SizedBox.shrink();
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (activeQuota != null && !activeQuota.hasSubscription) ...[
              SubscriptionLimitHint(
                snapshot: activeQuota,
                compact: true,
                onSubscribed: () => setState(_load),
              ),
              const SizedBox(height: 6),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: exhausted
                    ? const Color(0xFFFFFBEB)
                    : const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: exhausted
                      ? const Color(0xFFF59E0B).withValues(alpha: 0.45)
                      : const Color(0xFF10B981).withValues(alpha: 0.30),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        widget.title ?? data?.title ?? 'لماذا جاءت الكلمة هنا؟',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: exhausted
                              ? const Color(0xFFB45309)
                              : const Color(0xFF047857),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Icon(
                        exhausted
                            ? Icons.lock_outline_rounded
                            : Icons.lightbulb_outline_rounded,
                        size: 14,
                        color: exhausted
                            ? const Color(0xFFB45309)
                            : const Color(0xFF047857),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (isLoading)
                    const Text(
                      'جاري معرفة المعنى في السياق...',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                      textAlign: TextAlign.right,
                      textDirection: TextDirection.rtl,
                    )
                  else if (exhausted)
                    InkWell(
                      onTap: () async {
                        final ok = await NovelSubscriptionSheet.show(
                          context,
                          message:
                              'انتهت المرات المجانية لمعرفة السبب في السياق (10 مرات). اشترك لفتحها بلا حدود.',
                        );
                        if (ok == true && mounted) setState(_load);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: const Text(
                          'وصلت للحد المجاني (10 مرات). اضغط هنا للاشتراك ومعرفة سبب كل كلمة بلا حدود.',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF92400E),
                            height: 1.45,
                          ),
                          textAlign: TextAlign.right,
                          textDirection: TextDirection.rtl,
                        ),
                      ),
                    )
                  else if (_requiresExplicitRequest)
                    FilledButton.icon(
                      onPressed: _startExplicitRequest,
                      icon: const Icon(
                        Icons.lightbulb_outline_rounded,
                        size: 18,
                      ),
                      label: const Text(
                        'معرفة السبب',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD1FAE5),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: const Color(
                            0xFF10B981,
                          ).withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (data!.englishBody.trim().isNotEmpty) ...[
                            Text(
                              data.englishBody,
                              style: const TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF065F46),
                                height: 1.5,
                              ),
                              textAlign: TextAlign.left,
                              textDirection: TextDirection.ltr,
                            ),
                            if (data.body.trim().isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Divider(
                                height: 1,
                                color: const Color(
                                  0xFF10B981,
                                ).withValues(alpha: 0.25),
                              ),
                              const SizedBox(height: 6),
                            ],
                          ],
                          if (data.body.trim().isNotEmpty)
                            Text(
                              data.body,
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: data.englishBody.trim().isNotEmpty
                                    ? 12.5
                                    : 13,
                                fontWeight: data.englishBody.trim().isNotEmpty
                                    ? FontWeight.w600
                                    : FontWeight.w700,
                                color: data.englishBody.trim().isNotEmpty
                                    ? const Color(0xFF047857)
                                    : const Color(0xFF065F46),
                                height: 1.48,
                              ),
                              textAlign: TextAlign.right,
                              textDirection: TextDirection.rtl,
                            ),
                          if (widget.onOpenAssistant != null &&
                              data.body.trim().isNotEmpty) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  widget.onOpenAssistant!(data.body),
                              icon: const Icon(Icons.forum_outlined, size: 16),
                              label: const Text(
                                'الاستعانة بالذكاء الاصطناعي لمناقشة الكلمة بشكل أوسع',
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
