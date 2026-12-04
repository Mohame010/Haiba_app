import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:material_ui/material_ui.dart';
import 'novel_icons.dart';

import '../../../core/theme/app_colors.dart';

class NovelBookmarksSheet extends StatelessWidget {
  const NovelBookmarksSheet({
    super.key,
    required this.chapterTitle,
    required this.positions,
    required this.formatTime,
    required this.onDelete,
  });

  final String chapterTitle;
  final List<int> positions;
  final String Function(int milliseconds) formatTime;
  final Future<void> Function(int milliseconds) onDelete;

  @override
  Widget build(BuildContext context) {
    final newestFirst = positions.reversed.toList(growable: false);
    return DraggableScrollableSheet(
      initialChildSize: .56,
      minChildSize: .38,
      maxChildSize: .86,
      expand: false,
      builder: (context, controller) => Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28.r)),
        ),
        child: Column(
          children: [
            SizedBox(height: 11.h),
            Container(
              width: 42.w,
              height: 4.h,
              decoration: BoxDecoration(
                color: const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(4.r),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 14.h),
              child: Row(
                children: [
                  Container(
                    width: 48.w,
                    height: 48.w,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF7C3AED), Color(0xFF4F46E5)],
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                      ),
                      borderRadius: BorderRadius.circular(16.r),
                    ),
                    child: const NovelIcon(
                      NovelIconKind.bookmarksRounded,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'علاماتك المرجعية',
                          style: TextStyle(
                            color: const Color(0xFF0F172A),
                            fontSize: 17.sp,
                            fontWeight: FontWeight.w800,
                            fontFamily: 'IBM',
                          ),
                        ),
                        SizedBox(height: 3.h),
                        Text(
                          chapterTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: const Color(0xFF64748B),
                            fontSize: 12.sp,
                            fontFamily: 'IBM',
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 11.w,
                      vertical: 7.h,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE9FE),
                      borderRadius: BorderRadius.circular(20.r),
                    ),
                    child: Text(
                      '${positions.length}',
                      style: TextStyle(
                        color: const Color(0xFF6D28D9),
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'IBM',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.border.withAlpha(120)),
            Expanded(
              child: positions.isEmpty
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.all(28.w),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            NovelIcon(
                              NovelIconKind.bookmarkAddOutlined,
                              size: 42.sp,
                              color: const Color(0xFF94A3B8),
                            ),
                            SizedBox(height: 10.h),
                            Text(
                              'لسه مفيش علامات في الفصل ده',
                              style: TextStyle(
                                color: const Color(0xFF334155),
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w700,
                                fontFamily: 'IBM',
                              ),
                            ),
                            SizedBox(height: 5.h),
                            Text(
                              'احفظ موضعك الحالي وارجع له وقت ما تحب.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: const Color(0xFF64748B),
                                fontSize: 12.sp,
                                fontFamily: 'IBM',
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      controller: controller,
                      padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 24.h),
                      itemCount: newestFirst.length,
                      separatorBuilder: (_, _) => SizedBox(height: 9.h),
                      itemBuilder: (context, index) {
                        final position = newestFirst[index];
                        return Material(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18.r),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18.r),
                            onTap: () => Navigator.of(context).pop(position),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 14.w,
                                vertical: 12.h,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 40.w,
                                    height: 40.w,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFF7ED),
                                      borderRadius: BorderRadius.circular(13.r),
                                    ),
                                    child: const NovelIcon(
                                      NovelIconKind.bookmarkRounded,
                                      color: Color(0xFFD97706),
                                    ),
                                  ),
                                  SizedBox(width: 12.w),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          chapterTitle,
                                          style: TextStyle(
                                            color: const Color(0xFF0F172A),
                                            fontSize: 13.sp,
                                            fontWeight: FontWeight.w700,
                                            fontFamily: 'IBM',
                                          ),
                                        ),
                                        SizedBox(height: 3.h),
                                        Text(
                                          'موضع القراءة المحفوظ',
                                          style: TextStyle(
                                            color: const Color(0xFF64748B),
                                            fontSize: 11.sp,
                                            fontFamily: 'IBM',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    formatTime(position),
                                    textDirection: TextDirection.ltr,
                                    style: TextStyle(
                                      color: const Color(0xFF4F46E5),
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w800,
                                      fontFamily: 'IBM',
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () => onDelete(position),
                                    icon: const NovelIcon(
                                      NovelIconKind.deleteOutlineRounded,
                                      color: Colors.red,
                                    ),
                                  ),
                                  SizedBox(width: 6.w),
                                  NovelIcon(
                                    NovelIconKind.chevronRightRounded,
                                    size: 20.sp,
                                    color: const Color(0xFF94A3B8),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
