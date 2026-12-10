import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:shimmer/shimmer.dart';
import 'novel_icons.dart';

import '../../../core/theme/app_colors.dart';

class NovelReaderLoadingView extends StatelessWidget {
  const NovelReaderLoadingView({
    super.key,
    this.message = 'جارٍ تحميل الرواية...',
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          message,
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w700,
            fontFamily: 'IBM',
          ),
        ),
      ),
      body: SafeArea(
        child: Shimmer.fromColors(
          baseColor: Colors.grey.shade300,
          highlightColor: Colors.grey.shade100,
          child: Stack(
            children: [
              ListView(
                padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 190.h),
                children: [
                  SizedBox(
                    height: 54.h,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: 7,
                      separatorBuilder: (_, _) => SizedBox(width: 10.w),
                      itemBuilder: (_, index) => Container(
                        width: index == 0 ? 72.w : 64.w,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18.r),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 26.h),
                  Row(
                    children: [
                      Container(
                        width: 30.w,
                        height: 30.w,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(9.r),
                        ),
                      ),
                      SizedBox(width: 12.w),
                      Container(
                        width: 90.w,
                        height: 10.h,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8.r),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 20.h),
                  Container(
                    width: double.infinity,
                    height: 3.h,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(4.r),
                    ),
                  ),
                  SizedBox(height: 28.h),
                  _ReaderParagraphSkeleton(
                    widths: [0.95, 0.83, 0.91, 0.76, 0.88, 0.56],
                  ),
                  SizedBox(height: 12.h),
                  _ReaderTranslationSkeleton(),
                  SizedBox(height: 28.h),
                  _ReaderParagraphSkeleton(
                    widths: [0.86, 0.93, 0.72, 0.96, 0.81, 0.64],
                  ),
                  SizedBox(height: 12.h),
                  _ReaderTranslationSkeleton(),
                ],
              ),
              PositionedDirectional(
                top: 18.h,
                end: 20.w,
                child: Container(
                  width: 62.w,
                  height: 62.w,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 12.h),
                  color: Colors.white,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 190.w,
                        height: 12.h,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(8.r),
                        ),
                      ),
                      SizedBox(height: 20.h),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _PlayerControlSkeleton(size: 30.w),
                          _PlayerControlSkeleton(size: 34.w),
                          _PlayerControlSkeleton(size: 42.w),
                          _PlayerControlSkeleton(size: 58.w),
                          _PlayerControlSkeleton(size: 34.w),
                        ],
                      ),
                    ],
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

class _ReaderParagraphSkeleton extends StatelessWidget {
  const _ReaderParagraphSkeleton({required this.widths});

  final List<double> widths;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsetsDirectional.only(start: 14.w),
    decoration: BoxDecoration(
      border: BorderDirectional(
        start: BorderSide(color: Colors.white, width: 2.w),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final width in widths)
          Padding(
            padding: EdgeInsets.only(bottom: 17.h),
            child: FractionallySizedBox(
              widthFactor: width,
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                height: 19.h,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(5.r),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _ReaderTranslationSkeleton extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      FractionallySizedBox(
        widthFactor: .82,
        child: Container(
          height: 13.h,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(5.r),
          ),
        ),
      ),
      SizedBox(height: 9.h),
      FractionallySizedBox(
        widthFactor: .56,
        child: Container(
          height: 13.h,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(5.r),
          ),
        ),
      ),
    ],
  );
}

class _PlayerControlSkeleton extends StatelessWidget {
  const _PlayerControlSkeleton({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      color: Colors.white,
      shape: BoxShape.circle,
    ),
  );
}

class NovelReaderSubscriptionView extends StatelessWidget {
  const NovelReaderSubscriptionView({super.key, required this.onShowPaywall});

  final VoidCallback onShowPaywall;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(28.w),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72.w,
                  height: 72.w,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFEF3C7), Color(0xFFFDE68A)],
                    ),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFF59E0B).withAlpha(35),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const NovelIcon(
                    NovelIconKind.lockRounded,
                    size: 34,
                    color: Color(0xFFD97706),
                  ),
                ),
                SizedBox(height: 18.h),
                Text(
                  'هذه الرواية ضمن مكتبة المشتركين',
                  style: TextStyle(
                    fontSize: 16.5.sp,
                    fontWeight: FontWeight.w800,
                    fontFamily: 'IBM',
                    color: AppColors.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 8.h),
                Text(
                  'اشترك الآن للوصول الكامل إلى جميع فصول الروايات والاستماع الصوتي غير المحدود.',
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    color: AppColors.textSecondary,
                    fontFamily: 'IBM',
                    height: 1.45,
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 20.h),
                FilledButton.icon(
                  onPressed: onShowPaywall,
                  icon: const NovelIcon(NovelIconKind.workspacePremiumRounded),
                  label: const Text(
                    'عرض باقات الاشتراك',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    minimumSize: Size(180.w, 48.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14.r),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NovelReaderUnavailableView extends StatelessWidget {
  const NovelReaderUnavailableView({
    super.key,
    required this.error,
    required this.onRetry,
  });

  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(28.w),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64.w,
                  height: 64.w,
                  decoration: BoxDecoration(
                    color: AppColors.error.withAlpha(16),
                    shape: BoxShape.circle,
                  ),
                  child: NovelIcon(
                    NovelIconKind.menuBookRounded,
                    size: 30.sp,
                    color: AppColors.error,
                  ),
                ),
                SizedBox(height: 16.h),
                Text(
                  error == null
                      ? 'الرواية غير متاحة حاليًا'
                      : 'تعذر تحميل الرواية',
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w800,
                    fontFamily: 'IBM',
                    color: AppColors.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 8.h),
                Text(
                  'يرجى التأكد من اتصالك بالإنترنت ثم إعادة المحاولة.',
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: AppColors.textSecondary,
                    fontFamily: 'IBM',
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 18.h),
                FilledButton(
                  onPressed: onRetry,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: EdgeInsets.symmetric(
                      horizontal: 24.w,
                      vertical: 10.h,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                  ),
                  child: const Text(
                    'إعادة المحاولة',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
