import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'novel_icons.dart';

import '../../../core/theme/app_colors.dart';

class _DropdownOption {
  const _DropdownOption({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;
}

class NovelReaderPlayerPanel extends StatelessWidget {
  const NovelReaderPlayerPanel({
    super.key,
    required this.isPlaying,
    required this.isCompleted,
    required this.downloadProgress,
    required this.listeningStatus,
    required this.playbackRateLabel,
    required this.readerVoiceId,
    required this.femaleVoiceId,
    required this.maleVoiceId,
    required this.onSeekBy,
    required this.onToggleAudio,
    required this.onPlaybackRateChanged,
    required this.onReaderVoiceChanged,
    required this.onToggleNotes,
    required this.onEnterFocusMode,
    required this.isCollapsed,
    required this.onToggleCollapsed,
    this.onSavedWords,
    this.savedWordsCount = 0,
  });

  final bool isPlaying;
  final bool isCompleted;
  final double? downloadProgress;
  final String listeningStatus;
  final String playbackRateLabel;
  final String readerVoiceId;
  final String femaleVoiceId;
  final String maleVoiceId;
  final ValueChanged<Duration> onSeekBy;
  final VoidCallback onToggleAudio;
  final ValueChanged<double> onPlaybackRateChanged;
  final ValueChanged<String> onReaderVoiceChanged;
  final VoidCallback onToggleNotes;
  final VoidCallback onEnterFocusMode;
  final bool isCollapsed;
  final VoidCallback onToggleCollapsed;
  final VoidCallback? onSavedWords;
  final int savedWordsCount;

  void _showDropdown({
    required BuildContext context,
    required String title,
    required List<_DropdownOption> options,
  }) {
    final overlay = Overlay.of(context);
    final target = context.findRenderObject();
    if (target is! RenderBox) return;

    final position = target.localToGlobal(Offset.zero);
    final size = target.size;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => entry.remove(),
            ),
          ),
          Positioned(
            left: (position.dx + size.width / 2 - 120.w)
                .clamp(16.0, MediaQuery.sizeOf(overlayContext).width - 256.w)
                .toDouble(),
            bottom:
                MediaQuery.sizeOf(overlayContext).height - position.dy + 8.h,
            width: 240.w,
            child: Material(
              elevation: 8,
              borderRadius: BorderRadius.circular(16.r),
              clipBehavior: Clip.antiAlias,
              color: Colors.white,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 6.h),
                    child: Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5.sp,
                        fontFamily: 'IBM',
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  for (final option in options)
                    InkWell(
                      onTap: () {
                        entry.remove();
                        option.onSelected();
                      },
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16.w,
                          vertical: 12.h,
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 28.w,
                              child: option.selected
                                  ? const NovelIcon(
                                      NovelIconKind.checkRounded,
                                      color: AppColors.primary,
                                    )
                                  : null,
                            ),
                            Expanded(
                              child: Text(
                                option.label,
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  fontSize: 13.sp,
                                  fontWeight: option.selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: option.selected
                                      ? AppColors.primary
                                      : AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    overlay.insert(entry);
  }

  Widget _buildCollapsedControls() => Row(
    children: [
      IconButton(
        tooltip: 'توسيع مشغل الصوت',
        onPressed: onToggleCollapsed,
        icon: const NovelIcon(NovelIconKind.expandLessRounded),
      ),
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'مشغل الصوت',
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            if (listeningStatus.isNotEmpty)
              Text(
                listeningStatus,
                style: TextStyle(
                  fontSize: 10.sp,
                  fontFamily: 'IBM',
                  color: AppColors.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
      ),
      IconButton(
        tooltip: isCompleted
            ? 'إعادة الاستماع من البداية'
            : isPlaying
            ? 'إيقاف مؤقت'
            : 'تشغيل الصوت',
        onPressed: onToggleAudio,
        icon: NovelIcon(
          isCompleted
              ? NovelIconKind.replayCircleFilledRounded
              : isPlaying
              ? NovelIconKind.pauseCircleFilledRounded
              : NovelIconKind.playCircleFillRounded,
          color: AppColors.primary,
          size: 30.sp,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 6,
      shadowColor: Colors.black.withAlpha(20),
      child: Container(
        padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 14.h),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(
            top: BorderSide(color: AppColors.border.withAlpha(80)),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isCollapsed) _buildCollapsedControls(),
            if (!isCollapsed) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'مشغل الصوت',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'تصغير مشغل الصوت',
                    onPressed: onToggleCollapsed,
                    icon: const NovelIcon(NovelIconKind.expandMoreRounded),
                  ),
                ],
              ),
              if (listeningStatus.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(bottom: 6.h),
                  child: Text(
                    listeningStatus,
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      fontFamily: 'IBM',
                      color: AppColors.textSecondary,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'تأخير 5 ثوانٍ',
                      onPressed: () => onSeekBy(const Duration(seconds: -5)),
                      icon: NovelIcon(
                        NovelIconKind.replay5Rounded,
                        size: 24.sp,
                      ),
                    ),
                    SizedBox(width: 4.w),
                    IconButton(
                      tooltip: isCompleted
                          ? 'إعادة الاستماع من البداية'
                          : isPlaying
                          ? 'إيقاف مؤقت'
                          : 'تشغيل الصوت',
                      onPressed: onToggleAudio,
                      iconSize: 46.sp,
                      icon: isCompleted
                          ? const NovelIcon(
                              NovelIconKind.replayCircleFilledRounded,
                              color: AppColors.primary,
                            )
                          : isPlaying
                          ? const NovelIcon(
                              NovelIconKind.pauseCircleFilledRounded,
                              color: AppColors.primary,
                            )
                          : const NovelIcon(
                              NovelIconKind.playCircleFillRounded,
                              color: AppColors.primary,
                            ),
                    ),
                    SizedBox(width: 4.w),
                    IconButton(
                      tooltip: 'تقديم 5 ثوانٍ',
                      onPressed: () => onSeekBy(const Duration(seconds: 5)),
                      icon: NovelIcon(
                        NovelIconKind.forward5Rounded,
                        size: 24.sp,
                      ),
                    ),
                    SizedBox(width: 6.w),
                    Builder(
                      builder: (speedContext) => Material(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10.r),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10.r),
                          onTap: () => _showDropdown(
                            context: speedContext,
                            title: 'سرعة الصوت',
                            options: [
                              for (final rate in [
                                .25,
                                .5,
                                .75,
                                1.0,
                                1.25,
                                1.5,
                                2.0,
                              ])
                                _DropdownOption(
                                  label: '${rate}x',
                                  selected: playbackRateLabel == '${rate}x',
                                  onSelected: () => onPlaybackRateChanged(rate),
                                ),
                            ],
                          ),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 10.w,
                              vertical: 7.h,
                            ),
                            child: Text(
                              playbackRateLabel,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12.sp,
                                fontFamily: 'IBM',
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (onSavedWords != null)
                      IconButton(
                        tooltip: 'حصيلة الكلمات المحفوظة',
                        onPressed: onSavedWords,
                        icon: Badge.count(
                          count: savedWordsCount,
                          isLabelVisible: savedWordsCount > 0,
                          child: NovelIcon(
                            NovelIconKind.collectionsBookmarkOutlined,
                            size: 22.sp,
                          ),
                        ),
                      ),
                    IconButton(
                      tooltip: 'ملاحظات الفصل',
                      onPressed: onToggleNotes,
                      icon: NovelIcon(
                        NovelIconKind.stickyNote2Outlined,
                        size: 22.sp,
                      ),
                    ),
                    IconButton(
                      tooltip: 'وضع القراءة الكامل',
                      onPressed: onEnterFocusMode,
                      icon: NovelIcon(
                        NovelIconKind.fullscreenRounded,
                        size: 24.sp,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
