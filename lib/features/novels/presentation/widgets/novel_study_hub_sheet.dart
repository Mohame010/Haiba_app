import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../lectures/presentation/widgets/pdf_viewer_dialog.dart';
import '../../domain/novel_entities.dart';
import 'novel_icons.dart';

class NovelStudyHubSheet extends StatefulWidget {
  const NovelStudyHubSheet({
    super.key,
    required this.novel,
    required this.currentChapter,
    required this.quizResults,
    required this.onOpenChapterQuiz,
    required this.scrollController,
  });

  final Novel novel;
  final NovelChapter currentChapter;
  final Map<String, NovelChapterQuizResult> quizResults;
  final ValueChanged<NovelChapter> onOpenChapterQuiz;
  final ScrollController scrollController;

  static Future<void> show(
    BuildContext context, {
    required Novel novel,
    required NovelChapter currentChapter,
    required Map<String, NovelChapterQuizResult> quizResults,
    required ValueChanged<NovelChapter> onOpenChapterQuiz,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        minChildSize: 0.45,
        maxChildSize: 0.96,
        snap: true,
        snapSizes: const [0.78, 0.96],
        builder: (context, scrollController) => NovelStudyHubSheet(
          novel: novel,
          currentChapter: currentChapter,
          quizResults: quizResults,
          onOpenChapterQuiz: onOpenChapterQuiz,
          scrollController: scrollController,
        ),
      ),
    );
  }

  @override
  State<NovelStudyHubSheet> createState() => _NovelStudyHubSheetState();
}

class _NovelStudyHubSheetState extends State<NovelStudyHubSheet> {
  NovelResourceType? _typeFilter;

  void _openPdf(String url, String title) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PdfViewerModal(pdfUrl: url, title: title),
      ),
    );
  }

  void _openImage(NovelStudyResource resource) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _NovelImagePreviewScreen(
          imageUrl: resource.url,
          title: resource.title,
          description: resource.description,
        ),
      ),
    );
  }

  List<NovelStudyResource> get _filteredResources {
    final filter = _typeFilter;
    if (filter == null) return widget.novel.resources;
    return widget.novel.resources
        .where((item) => item.type == filter)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final novel = widget.novel;
    final chapter = widget.currentChapter;
    final quizChapters = novel.chapters
        .where((c) => c.questions.isNotEmpty)
        .toList(growable: false);
    final hasSummaryPdf =
        novel.summaryPdfUrl != null && novel.summaryPdfUrl!.trim().isNotEmpty;
    final hasChapterBrief =
        chapter.summaryPoints.isNotEmpty ||
        (chapter.summaryPdfUrl != null &&
            chapter.summaryPdfUrl!.trim().isNotEmpty);
    final hasAnyContent =
        hasSummaryPdf ||
        hasChapterBrief ||
        novel.resources.isNotEmpty ||
        quizChapters.isNotEmpty;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
        ),
        child: Column(
          children: [
            SizedBox(height: 10.h),
            Container(
              width: 40.w,
              height: 4.h,
              decoration: BoxDecoration(
                color: const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(18.w, 14.h, 18.w, 12.h),
              child: Row(
                children: [
                  Container(
                    width: 44.w,
                    height: 44.w,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)],
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                      ),
                      borderRadius: BorderRadius.circular(14.r),
                    ),
                    child: const Center(
                      child: NovelIcon(
                        NovelIconKind.schoolRounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'مركز المذاكرة والملخصات',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF0F172A),
                          ),
                        ),
                        SizedBox(height: 2.h),
                        Text(
                          novel.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 12.sp,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const NovelIcon(
                      NovelIconKind.closeRounded,
                      color: Color(0xFF475569),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            Expanded(
              child: !hasAnyContent
                  ? _buildEmptyState()
                  : ListView(
                      controller: widget.scrollController,
                      padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 28.h),
                      children: [
                        if (hasSummaryPdf) ...[
                          _buildMainSummaryCard(
                            url: novel.summaryPdfUrl!.trim(),
                            title:
                                (novel.summaryTitle?.trim().isNotEmpty ?? false)
                                ? novel.summaryTitle!.trim()
                                : 'ملخص الرواية الشامل',
                          ),
                          SizedBox(height: 18.h),
                        ],
                        if (hasChapterBrief) ...[
                          _buildSectionHeader(
                            title: 'ملخص الفصل الحالي',
                            subtitle: chapter.title,
                            icon: NovelIconKind.summarizeRounded,
                            accent: const Color(0xFF0F766E),
                          ),
                          SizedBox(height: 10.h),
                          _buildChapterBriefCard(chapter),
                          SizedBox(height: 18.h),
                        ],
                        if (novel.resources.isNotEmpty) ...[
                          _buildSectionHeader(
                            title: 'مرفقات وخرائط المراجعة',
                            subtitle:
                                'ملفات PDF وصور تلخيصية لأهم الأحداث والثيمات',
                            icon: NovelIconKind.layersRounded,
                            accent: const Color(0xFF1D4ED8),
                          ),
                          SizedBox(height: 10.h),
                          _buildResourceFilterRow(novel.resources),
                          SizedBox(height: 10.h),
                          for (final resource in _filteredResources)
                            Padding(
                              padding: EdgeInsets.only(bottom: 10.h),
                              child: _ResourceCard(
                                resource: resource,
                                onTap: () {
                                  if (resource.type == NovelResourceType.pdf) {
                                    _openPdf(resource.url, resource.title);
                                  } else {
                                    _openImage(resource);
                                  }
                                },
                              ),
                            ),
                          SizedBox(height: 10.h),
                        ],
                        if (quizChapters.isNotEmpty) ...[
                          _buildSectionHeader(
                            title: 'اختبارات الفصول',
                            subtitle:
                                'تدرب على أسئلة الامتحان وراجع الدليل من النص مباشرة',
                            icon: NovelIconKind.quizRounded,
                            accent: const Color(0xFF7C3AED),
                          ),
                          SizedBox(height: 10.h),
                          for (final quizChapter in quizChapters)
                            Padding(
                              padding: EdgeInsets.only(bottom: 10.h),
                              child: _ChapterQuizEntryCard(
                                chapter: quizChapter,
                                isCurrent: quizChapter.id == chapter.id,
                                result: widget.quizResults[quizChapter.id],
                                onTap: () {
                                  Navigator.of(context).pop();
                                  widget.onOpenChapterQuiz(quizChapter);
                                },
                              ),
                            ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMainSummaryCard({required String url, required String title}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openPdf(url, title),
        borderRadius: BorderRadius.circular(18.r),
        child: Ink(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF1E1B4B), Color(0xFF3730A3), Color(0xFF4F46E5)],
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
            ),
            borderRadius: BorderRadius.circular(18.r),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF3730A3).withValues(alpha: 0.25),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.all(16.w),
            child: Row(
              children: [
                Container(
                  width: 50.w,
                  height: 50.w,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14.r),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                    ),
                  ),
                  child: const Center(
                    child: NovelIcon(
                      NovelIconKind.pictureAsPdfRounded,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                ),
                SizedBox(width: 14.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 8.w,
                          vertical: 3.h,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          'ملف PDF للمراجعة السريعة',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 10.5.sp,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      SizedBox(height: 6.h),
                      Text(
                        title,
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 15.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(height: 3.h),
                      Text(
                        'ملخص مركز لأهم أحداث الرواية وشخصياتها للامتحان',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 11.5.sp,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 10.w),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12.w,
                    vertical: 8.h,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'فتح',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF312E81),
                        ),
                      ),
                      SizedBox(width: 4.w),
                      const NovelIcon(
                        NovelIconKind.openInNewRounded,
                        size: 15,
                        color: Color(0xFF312E81),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChapterBriefCard(NovelChapter chapter) {
    final hasPdf =
        chapter.summaryPdfUrl != null &&
        chapter.summaryPdfUrl!.trim().isNotEmpty;
    return Container(
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < chapter.summaryPoints.length; i++)
            Padding(
              padding: EdgeInsets.only(
                bottom: i == chapter.summaryPoints.length - 1 ? 0 : 10.h,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22.w,
                    height: 22.w,
                    margin: EdgeInsets.only(top: 1.h),
                    decoration: BoxDecoration(
                      color: const Color(0xFFCCFBF1),
                      borderRadius: BorderRadius.circular(7.r),
                    ),
                    child: Center(
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF0F766E),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: Text(
                      chapter.summaryPoints[i],
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 13.sp,
                        height: 1.55,
                        color: const Color(0xFF1E293B),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (hasPdf) ...[
            if (chapter.summaryPoints.isNotEmpty) SizedBox(height: 12.h),
            OutlinedButton.icon(
              onPressed: () => _openPdf(
                chapter.summaryPdfUrl!.trim(),
                'ملخص ${chapter.title}',
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0F766E),
                side: const BorderSide(color: Color(0xFF99F6E4)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12.r),
                ),
                padding: EdgeInsets.symmetric(vertical: 10.h),
              ),
              icon: const NovelIcon(
                NovelIconKind.pictureAsPdfRounded,
                size: 18,
                color: Color(0xFF0F766E),
              ),
              label: Text(
                'فتح ملخص الفصل بصيغة PDF',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildResourceFilterRow(List<NovelStudyResource> resources) {
    final hasPdf = resources.any((r) => r.type == NovelResourceType.pdf);
    final hasImage = resources.any((r) => r.type == NovelResourceType.image);
    if (!hasPdf || !hasImage) return const SizedBox.shrink();

    return Wrap(
      spacing: 8.w,
      children: [
        _FilterChip(
          label: 'الكل (${resources.length})',
          selected: _typeFilter == null,
          onTap: () => setState(() => _typeFilter = null),
        ),
        _FilterChip(
          label: 'ملفات PDF',
          selected: _typeFilter == NovelResourceType.pdf,
          onTap: () => setState(() => _typeFilter = NovelResourceType.pdf),
        ),
        _FilterChip(
          label: 'صور وخرائط',
          selected: _typeFilter == NovelResourceType.image,
          onTap: () => setState(() => _typeFilter = NovelResourceType.image),
        ),
      ],
    );
  }

  Widget _buildSectionHeader({
    required String title,
    required String subtitle,
    required NovelIconKind icon,
    required Color accent,
  }) {
    return Row(
      children: [
        Container(
          width: 32.w,
          height: 32.w,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10.r),
          ),
          child: Center(child: NovelIcon(icon, size: 18, color: accent)),
        ),
        SizedBox(width: 10.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 14.5.sp,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF0F172A),
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 11.5.sp,
                  color: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(28.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64.w,
              height: 64.w,
              decoration: BoxDecoration(
                color: const Color(0xFFE0E7FF),
                borderRadius: BorderRadius.circular(20.r),
              ),
              child: const Center(
                child: NovelIcon(
                  NovelIconKind.schoolRounded,
                  size: 32,
                  color: Color(0xFF4338CA),
                ),
              ),
            ),
            SizedBox(height: 14.h),
            Text(
              'لا توجد ملخصات أو اختبارات مضافة لهذه الرواية بعد',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 15.sp,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF0F172A),
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              'ستظهر هنا ملفات الملخصات بصيغة PDF وخرائط المراجعة واختبارات كل فصل بمجرد إضافتها.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 12.5.sp,
                height: 1.5,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? const Color(0xFF1E293B)
                  : const Color(0xFFE2E8F0),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : const Color(0xFF475569),
            ),
          ),
        ),
      ),
    );
  }
}

class _ResourceCard extends StatelessWidget {
  const _ResourceCard({required this.resource, required this.onTap});

  final NovelStudyResource resource;
  final VoidCallback onTap;

  String _categoryLabel(String raw) => switch (raw.toLowerCase()) {
    'timeline' => 'خط زمني',
    'characters' => 'شخصيات',
    'quotes' => 'اقتباسات',
    'themes' => 'ثيمات ورموز',
    'cheatsheet' => 'مراجعة سريعة',
    _ => 'ملخص',
  };

  @override
  Widget build(BuildContext context) {
    final isPdf = resource.type == NovelResourceType.pdf;
    final badgeBg = isPdf ? const Color(0xFFFEE2E2) : const Color(0xFFDBEAFE);
    final badgeFg = isPdf ? const Color(0xFFB91C1C) : const Color(0xFF1D4ED8);

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16.r),
        child: Container(
          padding: EdgeInsets.all(13.w),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            children: [
              Container(
                width: 44.w,
                height: 44.w,
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Center(
                  child: NovelIcon(
                    isPdf
                        ? NovelIconKind.pictureAsPdfRounded
                        : NovelIconKind.imageRounded,
                    color: badgeFg,
                    size: 22,
                  ),
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 7.w,
                            vertical: 2.h,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _categoryLabel(resource.category),
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 10.sp,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF475569),
                            ),
                          ),
                        ),
                        SizedBox(width: 6.w),
                        Text(
                          isPdf ? 'PDF' : 'صورة',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 10.sp,
                            fontWeight: FontWeight.w800,
                            color: badgeFg,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 5.h),
                    Text(
                      resource.title,
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    if (resource.description.isNotEmpty) ...[
                      SizedBox(height: 2.h),
                      Text(
                        resource.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 11.5.sp,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(width: 8.w),
              const NovelIcon(
                NovelIconKind.chevronLeftRounded,
                color: Color(0xFF64748B),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChapterQuizEntryCard extends StatelessWidget {
  const _ChapterQuizEntryCard({
    required this.chapter,
    required this.isCurrent,
    required this.result,
    required this.onTap,
  });

  final NovelChapter chapter;
  final bool isCurrent;
  final NovelChapterQuizResult? result;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final total = chapter.questions.length;
    final hasResult = result != null && result!.totalCount > 0;
    final ratio = hasResult ? result!.ratio : 0.0;
    final scoreColor = ratio >= 0.8
        ? const Color(0xFF059669)
        : ratio >= 0.5
        ? const Color(0xFFD97706)
        : const Color(0xFF7C3AED);

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16.r),
        child: Container(
          padding: EdgeInsets.all(13.w),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(
              color: isCurrent
                  ? const Color(0xFFC4B5FD)
                  : const Color(0xFFE2E8F0),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40.w,
                height: 40.w,
                decoration: BoxDecoration(
                  color: const Color(0xFFF3E8FF),
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Center(
                  child: Text(
                    '${chapter.order}',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF6D28D9),
                    ),
                  ),
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            chapter.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 13.5.sp,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        if (isCurrent)
                          Container(
                            margin: EdgeInsets.only(right: 6.w),
                            padding: EdgeInsets.symmetric(
                              horizontal: 7.w,
                              vertical: 2.h,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEDE9FE),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'الفصل الحالي',
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 10.sp,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF6D28D9),
                              ),
                            ),
                          ),
                      ],
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      hasResult
                          ? 'أفضل نتيجة: ${result!.correctCount} من ${result!.totalCount}'
                          : '$total أسئلة للمراجعة',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11.5.sp,
                        fontWeight: hasResult
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: hasResult
                            ? scoreColor
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 8.w),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
                decoration: BoxDecoration(
                  color: const Color(0xFF6D28D9),
                  borderRadius: BorderRadius.circular(10.r),
                ),
                child: Text(
                  hasResult ? 'إعادة' : 'ابدأ',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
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

class _NovelImagePreviewScreen extends StatelessWidget {
  const _NovelImagePreviewScreen({
    required this.imageUrl,
    required this.title,
    required this.description,
  });

  final String imageUrl;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF090D16),
        appBar: AppBar(
          backgroundColor: const Color(0xFF090D16),
          foregroundColor: Colors.white,
          elevation: 0,
          title: Text(
            title,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 15.5.sp,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4.0,
                child: Center(
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.contain,
                    loadingBuilder: (context, child, progress) {
                      if (progress == null) return child;
                      return const Center(
                        child: CircularProgressIndicator(
                          color: Color(0xFFA78BFA),
                        ),
                      );
                    },
                    errorBuilder: (context, error, stackTrace) => Padding(
                      padding: EdgeInsets.all(24.w),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const NovelIcon(
                            NovelIconKind.errorOutlineRounded,
                            color: Color(0xFFF87171),
                            size: 40,
                          ),
                          SizedBox(height: 10.h),
                          Text(
                            'تعذر تحميل الصورة الآن. تحقق من الاتصال وحاول مرة أخرى.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 13.sp,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (description.isNotEmpty)
              Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(18.w, 12.h, 18.w, 20.h),
                color: const Color(0xFF111827),
                child: Text(
                  description,
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 12.5.sp,
                    height: 1.5,
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
