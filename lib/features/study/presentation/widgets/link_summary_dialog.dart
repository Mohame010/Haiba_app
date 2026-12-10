import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../podcasts/data/services/podcast_translation_service.dart';

/// Detects URLs in extracted text and shows a content summary dialog
/// asking the user whether to open the link in the external browser.
class LinkSummaryDialog extends StatefulWidget {
  const LinkSummaryDialog({super.key, required this.url});

  final String url;

  static final RegExp urlRegex = RegExp(
    r'''((?:https?:\/\/|www\.)[^\s\)\]\}\>"',]+)''',
    caseSensitive: false,
  );

  static String? extractFirstUrl(String text) {
    final match = urlRegex.firstMatch(text.trim());
    if (match == null) return null;
    return _trimTrailingPunctuation(match.group(0) ?? '');
  }

  static String _trimTrailingPunctuation(String raw) {
    return raw.replaceAll(RegExp(r'[\.\,\;\:\!\?]+$'), '').trim();
  }

  static String normalizeUrl(String raw) {
    final clean = _trimTrailingPunctuation(raw);
    if (clean.toLowerCase().startsWith('http://') ||
        clean.toLowerCase().startsWith('https://')) {
      return clean;
    }
    return 'https://$clean';
  }

  static Future<void> show(BuildContext context, {required String url}) {
    final normalized = normalizeUrl(url);
    return showDialog<void>(
      context: context,
      builder: (_) => LinkSummaryDialog(url: normalized),
    );
  }

  @override
  State<LinkSummaryDialog> createState() => _LinkSummaryDialogState();
}

class _LinkSummaryDialogState extends State<LinkSummaryDialog> {
  bool _loading = true;
  String? _pageTitle;
  String? _summaryArabic;
  String? _summaryEnglish;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    try {
      final uri = Uri.parse(widget.url);
      final res = await http
          .get(
            uri,
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
              'Accept':
                  'text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.8',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode < 200 || res.statusCode >= 400) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = 'تعذر جلب معاينة الصفحة (رمز ${res.statusCode}).';
        });
        return;
      }

      final html = res.body;
      final title = _extractTitle(html);
      final metaDesc = _extractMetaDescription(html);
      final bodyExcerpt = _extractBodyExcerpt(html);

      final rawSummarySource = [
        if (metaDesc.isNotEmpty) metaDesc,
        if (bodyExcerpt.isNotEmpty && !metaDesc.contains(bodyExcerpt))
          bodyExcerpt,
      ].join(' — ').trim();

      final clippedEnglish = rawSummarySource.length > 420
          ? '${rawSummarySource.substring(0, 420)}...'
          : rawSummarySource;

      String titleAr = title;
      String summaryAr = '';
      final translator = PodcastTranslationService.instance;
      if (title.isNotEmpty && RegExp(r'[A-Za-z]{2,}').hasMatch(title)) {
        final t = await translator.translateTextFree(
          title,
          from: 'en',
          to: 'ar',
        );
        if (t.trim().isNotEmpty) titleAr = t.trim();
      }
      if (clippedEnglish.isNotEmpty) {
        if (RegExp(r'[A-Za-z]{2,}').hasMatch(clippedEnglish)) {
          summaryAr = (await translator.translateTextFree(
            clippedEnglish,
            from: 'en',
            to: 'ar',
          )).trim();
        } else {
          summaryAr = clippedEnglish;
        }
      }

      if (!mounted) return;
      setState(() {
        _loading = false;
        _pageTitle = titleAr.isNotEmpty ? titleAr : title;
        _summaryEnglish = clippedEnglish;
        _summaryArabic = summaryAr.isNotEmpty ? summaryAr : clippedEnglish;
        if ((_pageTitle ?? '').isEmpty && (_summaryArabic ?? '').isEmpty) {
          _error = 'الرابط جاهز للفتح، لكن الصفحة لا تحتوي على ملخص نصي واضح.';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل ملخص المحتوى من الرابط حاليًا.';
      });
    }
  }

  String _extractTitle(String html) {
    final m = RegExp(
      r'<title[^>]*>(.*?)</title>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (m == null) return '';
    return _cleanHtmlText(m.group(1) ?? '');
  }

  String _extractMetaDescription(String html) {
    final patterns = [
      RegExp(
        r'''<meta[^>]+(?:name|property)=["'](?:description|og:description)["'][^>]+content=["']([^"']+)["']''',
        caseSensitive: false,
      ),
      RegExp(
        r'''<meta[^>]+content=["']([^"']+)["'][^>]+(?:name|property)=["'](?:description|og:description)["']''',
        caseSensitive: false,
      ),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(html);
      if (m != null) {
        final text = _cleanHtmlText(m.group(1) ?? '');
        if (text.isNotEmpty) return text;
      }
    }
    return '';
  }

  String _extractBodyExcerpt(String html) {
    var cleaned = html
        .replaceAll(
          RegExp(
            r'<script[^>]*>.*?</script>',
            caseSensitive: false,
            dotAll: true,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'<style[^>]*>.*?</style>',
            caseSensitive: false,
            dotAll: true,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(r'<nav[^>]*>.*?</nav>', caseSensitive: false, dotAll: true),
          ' ',
        );
    final pMatches = RegExp(
      r'<p[^>]*>(.*?)</p>',
      caseSensitive: false,
      dotAll: true,
    ).allMatches(cleaned);
    final paragraphs = <String>[];
    for (final m in pMatches) {
      final t = _cleanHtmlText(m.group(1) ?? '');
      if (t.length >= 30) {
        paragraphs.add(t);
        if (paragraphs.join(' ').length >= 350) break;
      }
    }
    if (paragraphs.isNotEmpty) return paragraphs.join(' ');
    return _cleanHtmlText(cleaned);
  }

  String _cleanHtmlText(String raw) {
    return raw
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<void> _openInBrowser() async {
    final uri = Uri.tryParse(widget.url);
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح الرابط في المتصفح.')),
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titlePadding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
        contentPadding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.link_rounded,
                color: AppColors.primary,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'ملخص محتوى الرابط',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  widget.url,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.left,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 11.5,
                    color: Color(0xFF2563EB),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 10),
                      Text(
                        'جاري تلخيص محتوى الرابط...',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                if ((_pageTitle ?? '').isNotEmpty) ...[
                  Text(
                    _pageTitle!,
                    style: const TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if ((_summaryArabic ?? '').isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFF10B981).withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if ((_summaryEnglish ?? '').isNotEmpty &&
                            _summaryEnglish != _summaryArabic) ...[
                          Text(
                            _summaryEnglish!,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.left,
                            style: const TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 12,
                              color: Color(0xFF065F46),
                              fontWeight: FontWeight.w600,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Divider(
                            height: 1,
                            color: const Color(
                              0xFF10B981,
                            ).withValues(alpha: 0.25),
                          ),
                          const SizedBox(height: 6),
                        ],
                        Text(
                          _summaryArabic!,
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 12.5,
                            color: Color(0xFF047857),
                            fontWeight: FontWeight.w600,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (_error != null)
                  Text(
                    _error!,
                    style: const TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 12.5,
                      color: Color(0xFF64748B),
                    ),
                  ),
              ],
              const SizedBox(height: 14),
              const Text(
                'تفتح المحتوى؟',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(
              'لا',
              style: TextStyle(
                fontFamily: 'IBM',
                fontWeight: FontWeight.w700,
                color: Color(0xFF64748B),
              ),
            ),
          ),
          FilledButton.icon(
            onPressed: _openInBrowser,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.open_in_browser_rounded, size: 18),
            label: const Text(
              'نعم، افتحه في المتصفح',
              style: TextStyle(fontFamily: 'IBM', fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
