import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../educational_videos/presentation/screens/educational_videos_list_screen.dart';
import '../../../novels/presentation/widgets/vocabulary_hub_screen.dart';

class ExploreFeaturesScreen extends StatelessWidget {
  const ExploreFeaturesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 10.h),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'استكشف المنصة',
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 22.sp,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          SizedBox(height: 4.h),
                          Text(
                            'كل الأدوات والأقسام التعليمية مرتبة لتصل إليها بضغطة واحدة',
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 12.5.sp,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _buildCategoryHeader('اللغة والمفردات والاستماع'),
                  _buildGrid(context, [
                    _FeatureItem(
                      title: 'قاموسي وإمتحناتي',
                      subtitle: 'الكلمات المحفوظة، لعبة سامعني ؟، واختبارات AI',
                      badge: 'جديد',
                      icon: Icons.bookmarks_rounded,
                      color: AppColors.primary,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const VocabularyHubScreen(),
                        ),
                      ),
                    ),
                    _FeatureItem(
                      title: 'فيديوهات ومقابلات',
                      subtitle: 'فيديوهات بترجمة متزامنة ومعاني فورية للكلمات',
                      badge: 'تفاعلي',
                      icon: Icons.ondemand_video_rounded,
                      color: const Color(0xFF0284C7),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const EducationalVideosListScreen(),
                        ),
                      ),
                    ),
                    _FeatureItem(
                      title: 'البودكاستس والكتب الصوتية',
                      subtitle: 'حلقات صوتية ومرئية بمزامنة النص والترجمة',
                      icon: Icons.podcasts_rounded,
                      color: const Color(0xFF6366F1),
                      onTap: () => context.push(AppRoutes.podcasts),
                    ),
                    _FeatureItem(
                      title: 'الروايات والقصص',
                      subtitle: 'قراءة تفاعلية مع النطق وحفظ الكلمات',
                      icon: Icons.auto_stories_rounded,
                      color: const Color(0xFF0F766E),
                      onTap: () => context.push(AppRoutes.novels),
                    ),
                    _FeatureItem(
                      title: 'شعر وقصائد إنجليزية',
                      subtitle: 'قصائد مقسمة حسب المستويات مع التحليل',
                      icon: Icons.menu_book_rounded,
                      color: const Color(0xFF7C3AED),
                      onTap: () => context.push(AppRoutes.poetry),
                    ),
                  ]),
                  _buildCategoryHeader('المذاكرة والاختبارات'),
                  _buildGrid(context, [
                    _FeatureItem(
                      title: 'الامتحانات الشاملة',
                      subtitle: 'اختبارات الدروس والمراجعات النهائية',
                      icon: Icons.assignment_turned_in_rounded,
                      color: const Color(0xFFD97706),
                      onTap: () => context.push(AppRoutes.allExams),
                    ),
                    _FeatureItem(
                      title: 'بيئة المذاكرة',
                      subtitle:
                          'ذاكر ملفات PDF بالملاحظات والتظليل والذكاء الاصطناعي',
                      icon: Icons.edit_document,
                      color: const Color(0xFF059669),
                      onTap: () => context.push(AppRoutes.studyEnvironment),
                    ),
                    _FeatureItem(
                      title: 'تقييم المستوى',
                      subtitle: 'حدد مستواك الحالي واحصل على خطة مناسبة',
                      icon: Icons.analytics_rounded,
                      color: const Color(0xFF2563EB),
                      onTap: () => context.push(
                        AppRoutes.levelAssessmentIntro,
                        extra: false,
                      ),
                    ),
                  ]),
                  _buildCategoryHeader('التحدي والمنافسة'),
                  _buildGrid(context, [
                    _FeatureItem(
                      title: 'لعبة أبو العريف',
                      subtitle: 'تحديات لغوية ممتعة أوفلاين ومع زملائك',
                      icon: Icons.sports_esports_rounded,
                      color: const Color(0xFFDB2777),
                      onTap: () => context.push(AppRoutes.abuAlAreef),
                    ),
                    _FeatureItem(
                      title: 'لوحة الشرف والمكافآت',
                      subtitle: 'تابع نقاطك وترتيبك بين المتفوقين',
                      icon: Icons.emoji_events_rounded,
                      color: const Color(0xFFF59E0B),
                      onTap: () => context.push(AppRoutes.leaderboard),
                    ),
                  ]),
                  SliverToBoxAdapter(child: SizedBox(height: 24.h)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryHeader(String title) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 10.h),
        child: Text(
          title,
          style: TextStyle(
            fontFamily: 'IBM',
            fontSize: 15.5.sp,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _buildGrid(BuildContext context, List<_FeatureItem> items) {
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12.h,
          crossAxisSpacing: 12.w,
          childAspectRatio: 1.08,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) => _FeatureTile(item: items[index]),
          childCount: items.length,
        ),
      ),
    );
  }
}

class _FeatureItem {
  const _FeatureItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
    this.badge,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final String? badge;
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({required this.item});

  final _FeatureItem item;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20.r),
      child: InkWell(
        onTap: item.onTap,
        borderRadius: BorderRadius.circular(20.r),
        child: Container(
          padding: EdgeInsets.all(14.w),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20.r),
            border: Border.all(color: AppColors.border.withAlpha(90)),
            boxShadow: [
              BoxShadow(
                color: item.color.withAlpha(14),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 42.w,
                    height: 42.w,
                    decoration: BoxDecoration(
                      color: item.color.withAlpha(24),
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                    child: Icon(item.icon, color: item.color, size: 22.sp),
                  ),
                  if (item.badge != null)
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 8.w,
                        vertical: 3.h,
                      ),
                      decoration: BoxDecoration(
                        color: item.color.withAlpha(24),
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                      child: Text(
                        item.badge!,
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 9.5.sp,
                          fontWeight: FontWeight.w800,
                          color: item.color,
                        ),
                      ),
                    ),
                ],
              ),
              const Spacer(),
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: 3.h),
              Text(
                item.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 10.5.sp,
                  color: AppColors.textSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
