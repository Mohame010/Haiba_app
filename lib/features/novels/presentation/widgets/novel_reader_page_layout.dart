import 'dart:io';
import 'package:flutter/gestures.dart';
import 'novel_icons.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../domain/novel_entities.dart';
import 'novel_characters_section.dart';
import 'novel_reader_navigation_widgets.dart';

class NovelReaderPageLayout extends StatelessWidget {
  const NovelReaderPageLayout({
    super.key,
    required this.novel,
    required this.chapter,
    required this.pageColor,
    required this.foregroundColor,
    required this.backgroundPath,
    required this.readingFocusMode,
    required this.reader,
    required this.player,
    required this.ambientMixer,
    required this.floatingNotes,
    required this.chapterCountdown,
    required this.nextChapterTitle,
    required this.onNextChapter,
    required this.onSettings,
    this.editionLevels = const [],
    this.onSelectEdition,
    required this.onSelectChapter,
    required this.onCancelCountdown,
    required this.onExitFocusMode,
    required this.onSavedWords,
    required this.onBookmark,
    required this.onShowBookmarks,
    required this.savedWordsCount,
    this.chapterBookmarkCount = 0,
    this.bookmarkedChapterIds = const <String>{},
    this.preparationMessage,
    this.videoBackdrop,
    this.showVideo = true,
    this.onToggleVideo,
    this.showTranslation = true,
    this.onToggleTranslation,
    this.videoFullscreenMode = false,
    this.onToggleVideoFullscreen,
    this.fullscreenSubtitleOverlay,
    this.onOpenStudyHub,
    this.onOpenChapterQuiz,
    this.chapterQuizResult,
    this.evidenceActive = false,
    this.onClearEvidence,
    this.onReturnToQuiz,
    this.floatingCelebration,
  });

  final Novel novel;
  final NovelChapter chapter;
  final Color pageColor;
  final Color foregroundColor;
  final String? backgroundPath;
  final bool readingFocusMode;
  final String? preparationMessage;
  final Widget reader;
  final Widget player;
  final Widget ambientMixer;
  final Widget? floatingNotes;
  final int chapterCountdown;
  final String? nextChapterTitle;
  final VoidCallback? onNextChapter;
  final VoidCallback onSettings;
  final List<String> editionLevels;
  final ValueChanged<String>? onSelectEdition;
  final ValueChanged<NovelChapter> onSelectChapter;
  final VoidCallback onCancelCountdown;
  final VoidCallback onExitFocusMode;
  final VoidCallback onSavedWords;
  final VoidCallback onBookmark;
  final VoidCallback onShowBookmarks;
  final int savedWordsCount;
  final int chapterBookmarkCount;
  final Set<String> bookmarkedChapterIds;
  final Widget? videoBackdrop;
  final bool showVideo;
  final VoidCallback? onToggleVideo;
  final bool showTranslation;
  final VoidCallback? onToggleTranslation;
  final bool videoFullscreenMode;
  final VoidCallback? onToggleVideoFullscreen;
  final Widget? fullscreenSubtitleOverlay;
  final VoidCallback? onOpenStudyHub;
  final VoidCallback? onOpenChapterQuiz;
  final NovelChapterQuizResult? chapterQuizResult;
  final bool evidenceActive;
  final VoidCallback? onClearEvidence;
  final VoidCallback? onReturnToQuiz;
  final Widget? floatingCelebration;

  @override
  Widget build(BuildContext context) {
    Offset? focusPointerDown;
    return Scaffold(
      backgroundColor: videoFullscreenMode ? Colors.black : pageColor,
      appBar: (readingFocusMode || videoFullscreenMode)
          ? null
          : AppBar(
              backgroundColor: pageColor,
              foregroundColor: foregroundColor,
              elevation: 0,
              centerTitle: true,
              title: Text(
                novel.title,
                style: TextStyle(
                  fontSize: 16.5.sp,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'IBM',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                IconButton(
                  tooltip: 'إضافة علامة مرجعية',
                  onPressed: onBookmark,
                  icon: const NovelIcon(NovelIconKind.bookmarkAddOutlined),
                ),
                IconButton(
                  tooltip: 'العلامات المرجعية',
                  onPressed: onShowBookmarks,
                  icon: Badge.count(
                    count: chapterBookmarkCount,
                    isLabelVisible: chapterBookmarkCount > 0,
                    child: const NovelIcon(NovelIconKind.bookmarksOutlined),
                  ),
                ),
                if (onToggleTranslation != null)
                  IconButton(
                    tooltip: showTranslation
                        ? 'إخفاء الترجمة العربية'
                        : 'إظهار الترجمة العربية',
                    onPressed: onToggleTranslation,
                    icon: Icon(
                      showTranslation
                          ? Icons.translate_rounded
                          : Icons.subtitles_off_outlined,
                      color: showTranslation
                          ? (foregroundColor == Colors.white
                                ? const Color(0xFF34D399)
                                : const Color(0xFF059669))
                          : foregroundColor.withValues(alpha: 0.5),
                    ),
                  ),
                if (onToggleVideoFullscreen != null)
                  IconButton(
                    tooltip: 'تكبير الفيديو بملء الشاشة',
                    onPressed: onToggleVideoFullscreen,
                    icon: const Icon(Icons.fullscreen_rounded),
                  ),
                if (onToggleVideo != null)
                  IconButton(
                    tooltip: showVideo
                        ? 'إلغاء فيديو الرواية'
                        : 'عرض فيديو الرواية',
                    onPressed: onToggleVideo,
                    icon: NovelIcon(
                      showVideo
                          ? NovelIconKind.videocamRounded
                          : NovelIconKind.videocamOffOutlined,
                      color: showVideo
                          ? (foregroundColor == Colors.white
                                ? const Color(0xFFA78BFA)
                                : const Color(0xFF6D28D9))
                          : foregroundColor.withValues(alpha: 0.5),
                    ),
                  ),
                IconButton(
                  tooltip: 'إعدادات القراءة',
                  onPressed: onSettings,
                  icon: const NovelIcon(NovelIconKind.tuneRounded),
                ),
              ],
            ),
      body: SafeArea(
        child: Container(
          decoration: backgroundPath == null
              ? null
              : BoxDecoration(
                  image: DecorationImage(
                    image: FileImage(File(backgroundPath!)),
                    fit: BoxFit.cover,
                    colorFilter: ColorFilter.mode(
                      pageColor.withValues(alpha: .35),
                      BlendMode.srcOver,
                    ),
                  ),
                ),
          child: Stack(
            children: [
              if (videoBackdrop != null)
                Positioned.fill(child: RepaintBoundary(child: videoBackdrop!)),
              if (videoFullscreenMode)
                Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(14.w, 10.h, 14.w, 6.h),
                      child: Row(
                        children: [
                          Material(
                            color: Colors.black.withValues(alpha: 0.55),
                            shape: const CircleBorder(),
                            child: IconButton(
                              tooltip: 'الخروج من ملء الشاشة',
                              onPressed: onToggleVideoFullscreen,
                              icon: const Icon(
                                Icons.fullscreen_exit_rounded,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          SizedBox(width: 10.w),
                          Expanded(
                            child: Text(
                              '${novel.title} • ${chapter.title}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                shadows: const [
                                  Shadow(color: Colors.black87, blurRadius: 6),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (fullscreenSubtitleOverlay != null)
                      fullscreenSubtitleOverlay!,
                    player,
                  ],
                )
              else
                Column(
                  children: [
                    if (!readingFocusMode && editionLevels.length > 1)
                      _ReaderEditionBar(
                        editionLevels: editionLevels,
                        activeLevel: novel.level,
                        pageColor: pageColor,
                        foregroundColor: foregroundColor,
                        onSelectEdition: onSelectEdition,
                      ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      child: readingFocusMode
                          ? const SizedBox.shrink()
                          : novel.hideChapterTab
                          ? const SizedBox.shrink()
                          : NovelChapterBar(
                              novel: novel,
                              selectedChapterId: chapter.id,
                              bookmarkedChapterIds: bookmarkedChapterIds,
                              onSelected: onSelectChapter,
                            ),
                    ),
                    if (!readingFocusMode &&
                        (onOpenStudyHub != null || onOpenChapterQuiz != null))
                      _ReaderStudyBar(
                        novel: novel,
                        chapter: chapter,
                        quizResult: chapterQuizResult,
                        onOpenStudyHub: onOpenStudyHub,
                        onOpenChapterQuiz: onOpenChapterQuiz,
                      ),
                    if (!readingFocusMode)
                      NovelCharactersSection(
                        characters: novel.characters,
                        relationships: novel.characterRelationships,
                      ),
                    if (!readingFocusMode && evidenceActive)
                      _EvidenceBanner(
                        onClear: onClearEvidence,
                        onReturnToQuiz: onReturnToQuiz,
                      ),
                    Expanded(
                      child: Listener(
                        onPointerDown: readingFocusMode
                            ? (event) => focusPointerDown = event.position
                            : null,
                        onPointerUp: readingFocusMode
                            ? (event) {
                                final start = focusPointerDown;
                                focusPointerDown = null;
                                if (start != null &&
                                    (event.position - start).distance < 12) {
                                  onExitFocusMode();
                                }
                              }
                            : null,
                        child: reader,
                      ),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child:
                          !readingFocusMode &&
                              chapterCountdown > 0 &&
                              nextChapterTitle != null &&
                              onNextChapter != null
                          ? Padding(
                              padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 8.h),
                              child: NovelChapterCountdown(
                                seconds: chapterCountdown,
                                nextChapterTitle: nextChapterTitle!,
                                onNext: onNextChapter!,
                                onCancel: onCancelCountdown,
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      child: readingFocusMode
                          ? const SizedBox.shrink()
                          : novel.readerPdfPath == null
                          ? player
                          : _PdfPlayerPanel(player: player),
                    ),
                  ],
                ),
              if (!readingFocusMode) ambientMixer,
              if (preparationMessage != null)
                Positioned(
                  bottom: readingFocusMode ? 24.h : 90.h,
                  left: 20.w,
                  right: 20.w,
                  child: Center(
                    child: Material(
                      elevation: 8,
                      shadowColor: Colors.black26,
                      borderRadius: BorderRadius.circular(22.r),
                      color: const Color(0xFF1E1B4B).withAlpha(235),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16.w,
                          vertical: 9.h,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 14.w,
                              height: 14.w,
                              child: const CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFFA78BFA),
                              ),
                            ),
                            SizedBox(width: 9.w),
                            Text(
                              preparationMessage!,
                              style: TextStyle(
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w700,
                                fontFamily: 'IBM',
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              IgnorePointer(
                child: Center(
                  child: Image.asset(
                    'assets/image/haiba_without_bg.png',
                    width: 110.w,
                    color: Colors.white.withValues(alpha: .08),
                    colorBlendMode: BlendMode.modulate,
                  ),
                ),
              ),
              if (!readingFocusMode && floatingNotes != null) floatingNotes!,
              if (floatingCelebration != null)
                Positioned.fill(child: floatingCelebration!),
            ],
          ),
        ),
      ),
    );
  }
}

class _PdfPlayerPanel extends StatefulWidget {
  const _PdfPlayerPanel({required this.player});

  final Widget player;

  @override
  State<_PdfPlayerPanel> createState() => _PdfPlayerPanelState();
}

class _PdfPlayerPanelState extends State<_PdfPlayerPanel> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        height: 30,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragEnd: (details) {
            final velocity = details.primaryVelocity ?? 0;
            if (velocity.abs() > 80) {
              setState(() => _expanded = velocity < 0);
            }
          },
          child: Center(
            child: IconButton(
              tooltip: _expanded
                  ? 'تصغير أدوات التظليل والصوت'
                  : 'إظهار أدوات التظليل والصوت',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 64, minHeight: 30),
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(
                _expanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up,
              ),
            ),
          ),
        ),
      ),
      if (_expanded) widget.player,
    ],
  );
}

class _ReaderStudyBar extends StatelessWidget {
  const _ReaderStudyBar({
    required this.novel,
    required this.chapter,
    required this.quizResult,
    required this.onOpenStudyHub,
    required this.onOpenChapterQuiz,
  });

  final Novel novel;
  final NovelChapter chapter;
  final NovelChapterQuizResult? quizResult;
  final VoidCallback? onOpenStudyHub;
  final VoidCallback? onOpenChapterQuiz;

  @override
  Widget build(BuildContext context) {
    final hasPdf =
        novel.readerPdfPath != null ||
        (novel.summaryPdfUrl?.trim().isNotEmpty ?? false) ||
        novel.resources.any((r) => r.type == NovelResourceType.pdf);
    final quizCount = chapter.questions.length;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14.w, 0, 14.w, 8.h),
        child: Row(
          children: [
            if (onOpenStudyHub != null)
              Expanded(
                child: _StudyActionPill(
                  icon: NovelIconKind.schoolRounded,
                  label: 'ملخص ومرفقات',
                  badge: hasPdf ? 'PDF' : null,
                  accent: const Color(0xFF4338CA),
                  background: const Color(0xFFEEF2FF),
                  onTap: onOpenStudyHub!,
                ),
              ),
            if (onOpenStudyHub != null && onOpenChapterQuiz != null)
              SizedBox(width: 8.w),
            if (onOpenChapterQuiz != null)
              Expanded(
                child: _StudyActionPill(
                  icon: NovelIconKind.quizRounded,
                  label: 'اختبار الفصل',
                  badge: quizResult != null
                      ? '${quizResult!.correctCount}/${quizResult!.totalCount}'
                      : (quizCount > 0 ? '$quizCount' : null),
                  accent: const Color(0xFF6D28D9),
                  background: const Color(0xFFF5F3FF),
                  onTap: onOpenChapterQuiz!,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StudyActionPill extends StatelessWidget {
  const _StudyActionPill({
    required this.icon,
    required this.label,
    required this.badge,
    required this.accent,
    required this.background,
    required this.onTap,
  });

  final NovelIconKind icon;
  final String label;
  final String? badge;
  final Color accent;
  final Color background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(13.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13.r),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 11.w, vertical: 9.h),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              NovelIcon(icon, size: 17, color: accent),
              SizedBox(width: 6.w),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF1E293B),
                  ),
                ),
              ),
              if (badge != null) ...[
                SizedBox(width: 6.w),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 2.h),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badge!,
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 10.sp,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EvidenceBanner extends StatelessWidget {
  const _EvidenceBanner({required this.onClear, this.onReturnToQuiz});

  final VoidCallback? onClear;
  final VoidCallback? onReturnToQuiz;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        margin: EdgeInsets.fromLTRB(14.w, 0, 14.w, 6.h),
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
        decoration: BoxDecoration(
          color: const Color(0xFFECFDF5),
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(color: const Color(0xFF6EE7B7)),
        ),
        child: Row(
          children: [
            const NovelIcon(
              NovelIconKind.gpsFixedRounded,
              size: 16,
              color: Color(0xFF059669),
            ),
            SizedBox(width: 8.w),
            Expanded(
              child: Text(
                'تم تحديد موضع الإجابة داخل النص',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF065F46),
                ),
              ),
            ),
            if (onReturnToQuiz != null) ...[
              GestureDetector(
                onTap: onReturnToQuiz,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 4.h),
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'العودة للاختبار',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 10.w),
            ],
            if (onClear != null)
              GestureDetector(
                onTap: onClear,
                child: Text(
                  'إخفاء',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF059669),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReaderEditionBar extends StatelessWidget {
  const _ReaderEditionBar({
    required this.editionLevels,
    required this.activeLevel,
    required this.pageColor,
    required this.foregroundColor,
    this.onSelectEdition,
  });

  final List<String> editionLevels;
  final String activeLevel;
  final Color pageColor;
  final Color foregroundColor;
  final ValueChanged<String>? onSelectEdition;

  bool _isLevelSelected(String level) {
    final normalizedLevel = level.trim().toLowerCase();
    final normalizedActive = activeLevel.trim().toLowerCase();
    if (normalizedLevel == normalizedActive) return true;
    // Also match if activeLevel is one token inside a combined range like "B1 to B2".
    final tokens = normalizedLevel
        .split(RegExp(r'\s*(?:to|[-–—,/&+])\s*'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);
    return tokens.contains(normalizedActive);
  }

  @override
  Widget build(BuildContext context) {
    final isDarkPage = pageColor.computeLuminance() < 0.4;
    final barBg = isDarkPage
        ? Colors.white.withValues(alpha: 0.06)
        : foregroundColor.withValues(alpha: 0.045);
    final barBorder = foregroundColor.withValues(alpha: 0.10);

    return Container(
      margin: EdgeInsets.fromLTRB(14.w, 6.h, 14.w, 4.h),
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
      decoration: BoxDecoration(
        color: barBg,
        borderRadius: BorderRadius.circular(14.r),
        border: Border.all(color: barBorder),
      ),
      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(6.w),
            decoration: BoxDecoration(
              color: const Color(0xFF4F46E5).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9.r),
            ),
            child: Icon(
              Icons.layers_rounded,
              size: 15.sp,
              color: isDarkPage
                  ? const Color(0xFFA5B4FC)
                  : const Color(0xFF4F46E5),
            ),
          ),
          SizedBox(width: 8.w),
          Text(
            'المستوى',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 12.sp,
              fontWeight: FontWeight.w800,
              color: foregroundColor.withValues(alpha: 0.9),
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: SizedBox(
              height: 34.h,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: editionLevels.length,
                separatorBuilder: (_, _) => SizedBox(width: 8.w),
                itemBuilder: (context, index) {
                  final level = editionLevels[index];
                  final selected = _isLevelSelected(level);
                  final unselectedBg = isDarkPage
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.88);
                  final unselectedBorder = foregroundColor.withValues(
                    alpha: 0.18,
                  );

                  return Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => onSelectEdition?.call(level),
                      borderRadius: BorderRadius.circular(10.r),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        padding: EdgeInsets.symmetric(
                          horizontal: 12.w,
                          vertical: 6.h,
                        ),
                        decoration: BoxDecoration(
                          gradient: selected
                              ? const LinearGradient(
                                  begin: Alignment.topRight,
                                  end: Alignment.bottomLeft,
                                  colors: [
                                    Color(0xFF4F46E5),
                                    Color(0xFF6D28D9),
                                  ],
                                )
                              : null,
                          color: selected ? null : unselectedBg,
                          borderRadius: BorderRadius.circular(10.r),
                          border: Border.all(
                            color: selected
                                ? const Color(0xFF4F46E5)
                                : unselectedBorder,
                            width: 1.1,
                          ),
                          boxShadow: selected
                              ? [
                                  BoxShadow(
                                    color: const Color(
                                      0xFF4F46E5,
                                    ).withValues(alpha: 0.28),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (selected) ...[
                              Icon(
                                Icons.check_circle_rounded,
                                size: 13.sp,
                                color: Colors.white,
                              ),
                              SizedBox(width: 5.w),
                            ],
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                level,
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  fontSize: 12.sp,
                                  fontWeight: selected
                                      ? FontWeight.w800
                                      : FontWeight.w700,
                                  color: selected
                                      ? Colors.white
                                      : foregroundColor.withValues(alpha: 0.88),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
