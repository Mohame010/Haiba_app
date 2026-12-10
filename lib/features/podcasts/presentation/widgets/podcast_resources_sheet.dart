import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../lectures/presentation/widgets/pdf_viewer/pdf_editor_screen.dart';
import '../../domain/entities/podcast_entity.dart';

class PodcastResourcesSheet extends StatelessWidget {
  const PodcastResourcesSheet({
    super.key,
    required this.episode,
    required this.localExams,
  });

  final PodcastEpisode episode;
  final List<PodcastExamAttachment> localExams;

  static Future<void> show(
    BuildContext context, {
    required PodcastEpisode episode,
    required List<PodcastExamAttachment> localExams,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PodcastResourcesSheet(
        episode: episode,
        localExams: localExams,
      ),
    );
  }

  List<PodcastPdfAttachment> get _allPdfs => [
    ...episode.pdfAttachments,
  ];

  List<PodcastExamAttachment> get _allExams => [
    ...episode.exams,
    ...localExams,
  ];

  void _openPdf(BuildContext context, PodcastPdfAttachment pdf) {
    Navigator.of(context).pop();
    Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => PdfEditorScreen(
          pdfUrl: pdf.url,
          title: pdf.title,
        ),
      ),
    );
  }

  void _openExam(BuildContext context, PodcastExamAttachment exam) {
    Navigator.of(context).pop();
    context.push(AppRoutes.examDetails, extra: exam.id);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final subColor = isDark ? Colors.white70 : const Color(0xFF64748B);
    final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);

    final pdfs = _allPdfs;
    final exams = _allExams;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.82,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(
                color: subColor.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.auto_stories_rounded,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'مرفقات واختبارات الحلقة',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: textColor,
                          ),
                        ),
                        Text(
                          'ملفات PDF تفاعلية واختبارات مرتبطة بالبودكاست',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 12,
                            color: subColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (pdfs.isEmpty && exams.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: subColor.withValues(alpha: 0.15),
                          ),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              Icons.picture_as_pdf_outlined,
                              size: 42,
                              color: subColor.withValues(alpha: 0.6),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'لا توجد ملفات PDF أو اختبارات مرفقة بعد',
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: textColor,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'ستظهر هنا ملفات PDF والاختبارات المرفقة بهذه الحلقة.',
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 12,
                                color: subColor,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),

                    if (pdfs.isNotEmpty) ...[
                      _SectionHeader(
                        icon: Icons.picture_as_pdf_rounded,
                        color: const Color(0xFFEF4444),
                        title: 'ملفات الـ PDF (${pdfs.length})',
                        textColor: textColor,
                      ),
                      const SizedBox(height: 10),
                      ...pdfs.map(
                        (pdf) => Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(0xFFEF4444).withValues(alpha: 0.18),
                            ),
                          ),
                          child: ListTile(
                            onTap: () => _openPdf(context, pdf),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            leading: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.picture_as_pdf_rounded,
                                color: Color(0xFFEF4444),
                              ),
                            ),
                            title: Text(
                              pdf.title,
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: textColor,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              pdf.description?.isNotEmpty == true
                                  ? pdf.description!
                                  : 'اضغط للفتح في عارض الـ PDF التفاعلي',
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 11.5,
                                color: subColor,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(
                              Icons.open_in_new_rounded,
                              color: AppColors.primary,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ],

                    if (exams.isNotEmpty) ...[
                      if (pdfs.isNotEmpty) const SizedBox(height: 14),
                      _SectionHeader(
                        icon: Icons.quiz_rounded,
                        color: const Color(0xFF10B981),
                        title: 'الاختبارات (${exams.length})',
                        textColor: textColor,
                      ),
                      const SizedBox(height: 10),
                      ...exams.map(
                        (exam) => Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(0xFF10B981).withValues(alpha: 0.22),
                            ),
                          ),
                          child: ListTile(
                            onTap: () => _openExam(context, exam),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            leading: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.assignment_turned_in_rounded,
                                color: Color(0xFF10B981),
                              ),
                            ),
                            title: Text(
                              exam.title,
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: textColor,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              exam.description?.isNotEmpty == true
                                  ? exam.description!
                                  : 'اختبار تفاعلي على محتوى الحلقة',
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 11.5,
                                color: subColor,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(
                              Icons.arrow_forward_ios_rounded,
                              color: Color(0xFF10B981),
                              size: 16,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.color,
    required this.title,
    required this.textColor,
  });

  final IconData icon;
  final Color color;
  final String title;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontFamily: 'IBM',
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: textColor,
          ),
        ),
      ],
    );
  }
}
