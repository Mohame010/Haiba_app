import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../features/core/theme/app_colors.dart';
import '../../features/novels/data/free_dictionary_service.dart';
import '../../features/novels/presentation/widgets/novel_subscription_sheet.dart';
import '../services/feature_quota_service.dart';
import '../services/word_image_cache_service.dart';
import 'subscription_limit_hint.dart';
import 'word_image_zoom_viewer.dart';

/// Button that reveals a compact, zoomable image related to [word] on tap,
/// enforcing the monthly free quota (10/month) with a subscription hint.
class WordRelatedImageButton extends StatefulWidget {
  const WordRelatedImageButton({
    super.key,
    required this.word,
    this.languageCode = 'en',
  });

  final String word;
  final String languageCode;

  @override
  State<WordRelatedImageButton> createState() => _WordRelatedImageButtonState();
}

class _WordRelatedImageButtonState extends State<WordRelatedImageButton> {
  FeatureQuotaSnapshot? _quota;
  bool _loading = false;
  bool _revealed = false;
  String? _imageUrl;
  File? _cachedFile;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadQuota();
  }

  Future<void> _loadQuota() async {
    final s = await FeatureQuotaService.instance.getStatus(
      LimitedFeature.wordImage,
    );
    if (mounted) setState(() => _quota = s);
  }

  Future<void> _onShowImage() async {
    if (_loading) return;
    final clean = widget.word.trim();
    if (clean.isEmpty) return;

    final quota = await FeatureQuotaService.instance.consume(
      LimitedFeature.wordImage,
    );
    if (!mounted) return;
    setState(() => _quota = quota);

    if (!quota.allowed) {
      final ok = await NovelSubscriptionSheet.show(
        context,
        message:
            'انتهى الحد المجاني لعرض الصور التوضيحية (10 مرات شهريًا). اشترك لفتح الصور بلا حدود.',
      );
      if (ok == true && mounted) {
        await _loadQuota();
      }
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await WordImageCacheService.instance.ensureInitialized();
      final cached = WordImageCacheService.instance.getCachedImageFileSync(
        clean,
      );
      if (cached != null) {
        if (mounted) {
          setState(() {
            _cachedFile = cached;
            _revealed = true;
            _loading = false;
          });
        }
        return;
      }

      final visuals = await FreeDictionaryService.lookupWordVisuals(
        text: clean,
        languageCode: widget.languageCode,
      );
      final match = visuals.firstWhere(
        (v) => v.imageUrl.trim().isNotEmpty,
        orElse: () => const WordPhonetic(word: '', phonetic: ''),
      );
      if (match.imageUrl.trim().isEmpty) {
        if (mounted) {
          setState(() {
            _revealed = true;
            _loading = false;
            _error = 'لا توجد صورة متاحة لهذه الكلمة حاليًا.';
          });
        }
        return;
      }
      final file = await WordImageCacheService.instance.cacheWordImage(
        word: clean,
        imageUrl: match.imageUrl,
      );
      if (mounted) {
        setState(() {
          _imageUrl = match.imageUrl;
          _cachedFile = file;
          _revealed = true;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _revealed = true;
          _loading = false;
          _error = 'تعذر تحميل الصورة.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_quota != null && !_quota!.hasSubscription) ...[
            SubscriptionLimitHint(
              snapshot: _quota,
              compact: true,
              onSubscribed: _loadQuota,
            ),
            const SizedBox(height: 6),
          ],
          if (!_revealed)
            OutlinedButton.icon(
              onPressed: _loading ? null : _onShowImage,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: BorderSide(
                  color: AppColors.primary.withValues(alpha: 0.35),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: _loading
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.image_outlined, size: 17),
              label: Text(
                _loading ? 'جاري جلب الصورة...' : 'إظهار صورة توضيحية',
                style: const TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          else if (_error != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(
                _error!,
                style: const TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 11.5,
                  color: Color(0xFF64748B),
                ),
                textAlign: TextAlign.center,
              ),
            )
          else
            Container(
              height: 112,
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: _cachedFile != null && _cachedFile!.existsSync()
                        ? Image.file(_cachedFile!, fit: BoxFit.cover)
                        : Image.network(
                            _imageUrl ?? '',
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const Center(
                              child: Icon(
                                Icons.broken_image_outlined,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                          ),
                  ),
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => WordImageZoomViewer.open(
                          context,
                          word: widget.word,
                          imageFile: _cachedFile,
                          imageUrl: _imageUrl,
                        ),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.zoom_in_rounded,
                                size: 15,
                                color: Colors.white,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'تكبير',
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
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
            ),
        ],
      ),
    );
  }
}
