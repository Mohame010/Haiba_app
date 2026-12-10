import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/routing/app_routes.dart';
import '../../data/services/home_interstitial_ad_service.dart';
import '../../domain/entities/home_interstitial_ad.dart';

class HomeInterstitialAdOverlay extends StatefulWidget {
  const HomeInterstitialAdOverlay({super.key});

  @override
  State<HomeInterstitialAdOverlay> createState() =>
      _HomeInterstitialAdOverlayState();
}

class _HomeInterstitialAdOverlayState extends State<HomeInterstitialAdOverlay> {
  final _service = HomeInterstitialAdService();
  HomeInterstitialAd? _ad;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final ads = await _service.fetchAvailableAds();
      if (!mounted) return;
      setState(() {
        _ad = ads.firstOrNull;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _close() async {
    final ad = _ad;
    if (mounted) setState(() => _ad = null);
    if (ad != null) await _service.dismiss(ad.id);
  }

  Future<void> _openDestination() async {
    final ad = _ad;
    final route = ad?.actionRoute?.trim();
    if (ad == null || route == null || route.isEmpty || !mounted) return;

    // Remove the translucent InteractiveViewer layer before starting the
    // route transition. Keeping both opacity layers alive in the same frame
    // can trigger an Impeller validation error on some Android GPUs.
    await _close();
    if (!mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    final router = GoRouter.of(context);
    final rawExtra = ad.actionExtra?.trim();
    final extra = route == AppRoutes.main
        ? int.tryParse(rawExtra ?? '') ?? 0
        : route == AppRoutes.levelAssessmentIntro
        ? (rawExtra?.toLowerCase() == 'true')
        : rawExtra;
    router.push(route, extra: extra);
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (_loading || ad == null) return const SizedBox.shrink();

    return Positioned.fill(
      child: Material(
        color: Colors.black.withValues(alpha: .72),
        child: SafeArea(
          child: Stack(
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 18,
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final maxWidth = constraints.maxWidth;
                      final maxHeight = constraints.maxHeight;
                      final isWide = maxWidth / maxHeight > 1.15;
                      return ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: isWide ? maxWidth * .92 : maxWidth * .94,
                          maxHeight: maxHeight * .92,
                        ),
                        child: GestureDetector(
                          onTap: _openDestination,
                          child: InteractiveViewer(
                            minScale: 1,
                            maxScale: 4,
                            boundaryMargin: const EdgeInsets.all(40),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(18),
                              child: Image.network(
                                ad.imageUrl,
                                fit: BoxFit.contain,
                                loadingBuilder: (context, child, progress) =>
                                    progress == null
                                    ? child
                                    : const Center(
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                        ),
                                      ),
                                errorBuilder: (_, _, _) => const Center(
                                  child: Icon(
                                    Icons.broken_image_outlined,
                                    color: Colors.white,
                                    size: 48,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              PositionedDirectional(
                top: 10,
                end: 10,
                child: IconButton.filled(
                  onPressed: _close,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black.withValues(alpha: .62),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
              if (ad.title.trim().isNotEmpty)
                PositionedDirectional(
                  bottom: 8,
                  start: 20,
                  end: 20,
                  child: IgnorePointer(
                    child: Text(
                      ad.title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
