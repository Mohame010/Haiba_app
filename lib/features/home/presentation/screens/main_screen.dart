import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../../core/theme/app_colors.dart';
import '../../../lectures/presentation/screens/lectures_list_screen.dart';
import '../../../novels/presentation/widgets/vocabulary_hub_screen.dart';
import 'explore_features_screen.dart';
import 'home_screen.dart';
import 'profile_screen.dart';
import '../widgets/app_gate.dart';
import '../widgets/home_interstitial_ad_overlay.dart';

class MainScreen extends StatefulWidget {
  final int initialIndex;

  const MainScreen({super.key, this.initialIndex = 0});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  late int _currentIndex;
  int _homeRefreshSignal = 0;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(refreshSignal: _homeRefreshSignal),
      const LecturesListScreen(),
      const ExploreFeaturesScreen(),
      const VocabularyHubScreen(),
      const ProfileScreen(),
    ];

    return AppGate(
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: AppColors.background,
            body: IndexedStack(index: _currentIndex, children: screens),
            bottomNavigationBar: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(12),
                    blurRadius: 20,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 8.h,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildNavItem(0, Icons.home_rounded, 'الرئيسية'),
                      _buildNavItem(1, Icons.play_lesson_rounded, 'محاضراتي'),
                      _ExploreMagicNavItem(
                        isSelected: _currentIndex == 2,
                        onTap: () => setState(() {
                          _currentIndex = 2;
                        }),
                      ),
                      _buildNavItem(3, Icons.bookmarks_rounded, 'قاموسي'),
                      _buildNavItem(4, Icons.person_rounded, 'حسابي'),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_currentIndex == 0) const HomeInterstitialAdOverlay(),
        ],
      ),
    );
  }

  Widget _buildNavItem(
    int index,
    IconData icon,
    String label, {
    bool isHighlighted = false,
  }) {
    final isSelected = _currentIndex == index;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() {
          _currentIndex = index;
          if (index == 0) _homeRefreshSignal++;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(
          horizontal: isHighlighted ? 14.w : 10.w,
          vertical: 6.h,
        ),
        decoration: isSelected
            ? BoxDecoration(
                color: AppColors.primary.withAlpha(isHighlighted ? 26 : 16),
                borderRadius: BorderRadius.circular(14.r),
              )
            : isHighlighted
            ? BoxDecoration(
                color: AppColors.primary.withAlpha(10),
                borderRadius: BorderRadius.circular(14.r),
              )
            : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: (isSelected || isHighlighted)
                  ? AppColors.primary
                  : AppColors.textMuted,
              size: 23.w,
            ),
            SizedBox(height: 3.h),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.sp,
                fontWeight: isSelected || isHighlighted
                    ? FontWeight.w800
                    : FontWeight.w500,
                color: (isSelected || isHighlighted)
                    ? AppColors.primary
                    : AppColors.textMuted,
                fontFamily: 'IBM',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExploreMagicNavItem extends StatefulWidget {
  final bool isSelected;
  final VoidCallback onTap;

  const _ExploreMagicNavItem({required this.isSelected, required this.onTap});

  @override
  State<_ExploreMagicNavItem> createState() => _ExploreMagicNavItemState();
}

class _ExploreMagicNavItemState extends State<_ExploreMagicNavItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isSelected = widget.isSelected;
    const goldText = Color(0xFF78350F);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final t = _controller.value;
            // Smooth breathing glow across the cycle
            final pulse = 0.5 + 0.5 * math.sin(t * 2 * math.pi);
            // Shimmer sweep during the first 45% of the cycle, then gentle rest
            final shimmerProgress = t < 0.45 ? (t / 0.45) : -1.0;

            return Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16.r),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isSelected
                      ? const [
                          Color(0xFFFFE066),
                          Color(0xFFFFB703),
                          Color(0xFFE08E00),
                        ]
                      : const [
                          Color(0xFFFFF3C4),
                          Color(0xFFFFDF73),
                          Color(0xFFF6B93B),
                        ],
                ),
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFFFFF0A5)
                      : const Color(0xFFFFD166).withAlpha(190),
                  width: isSelected ? 1.4 : 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(
                      0xFFFFB703,
                    ).withAlpha((isSelected ? 85 : 42) + (pulse * 32).round()),
                    blurRadius: (isSelected ? 14 : 9) + (pulse * 4),
                    spreadRadius: isSelected ? 0.8 : 0.2,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16.r),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Subtle diagonal metallic shimmer
                    if (shimmerProgress >= 0)
                      Positioned.fill(
                        child: FractionalTranslation(
                          translation: Offset((shimmerProgress * 2.4) - 1.2, 0),
                          child: Transform.rotate(
                            angle: 0.35,
                            child: Container(
                              width: 18.w,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Colors.white.withAlpha(0),
                                    Colors.white.withAlpha(
                                      isSelected ? 115 : 95,
                                    ),
                                    Colors.white.withAlpha(0),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    // Tiny twinkling magic sparkles
                    _MagicSparkle(top: 3.h, right: 5.w, size: 8.w, phase: t),
                    _MagicSparkle(
                      bottom: 4.h,
                      left: 5.w,
                      size: 6.5.w,
                      phase: (t + 0.5) % 1.0,
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 15.w,
                        vertical: 6.h,
                      ),
                      child: child,
                    ),
                  ],
                ),
              ),
            );
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.explore_rounded,
                color: isSelected ? Colors.white : goldText,
                size: 23.w,
                shadows: isSelected
                    ? [
                        Shadow(
                          color: const Color(0xFF92400E).withAlpha(90),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ]
                    : null,
              ),
              SizedBox(height: 3.h),
              Text(
                'استكشف',
                style: TextStyle(
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w800,
                  color: isSelected ? Colors.white : goldText,
                  fontFamily: 'IBM',
                  shadows: isSelected
                      ? [
                          Shadow(
                            color: const Color(0xFF92400E).withAlpha(90),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MagicSparkle extends StatelessWidget {
  final double? top;
  final double? bottom;
  final double? left;
  final double? right;
  final double size;
  final double phase;

  const _MagicSparkle({
    this.top,
    this.bottom,
    this.left,
    this.right,
    required this.size,
    required this.phase,
  });

  @override
  Widget build(BuildContext context) {
    final twinkle = 0.5 + 0.5 * math.sin(phase * 2 * math.pi);
    final floatOffset = (twinkle - 0.5) * 2.5;

    return Positioned(
      top: top != null ? top! + floatOffset : null,
      bottom: bottom != null ? bottom! - floatOffset : null,
      left: left,
      right: right,
      child: IgnorePointer(
        child: Opacity(
          opacity: 0.25 + (twinkle * 0.7),
          child: Transform.scale(
            scale: 0.65 + (twinkle * 0.45),
            child: Icon(Icons.auto_awesome, size: size, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
