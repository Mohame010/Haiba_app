import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../novels/domain/novel_entities.dart';

class SavedStudyExam {
  const SavedStudyExam({
    required this.id,
    required this.title,
    required this.pageNumbers,
    required this.questions,
    required this.createdAt,
    this.lastScore,
    this.bestScore,
    this.lastCompletedAt,
  });

  final String id;
  final String title;
  final List<int> pageNumbers;
  final List<NovelChapterQuestion> questions;
  final DateTime createdAt;
  final int? lastScore;
  final int? bestScore;
  final DateTime? lastCompletedAt;

  int get totalQuestions => questions.length;

  SavedStudyExam withScore(int score) {
    final nextBest = bestScore == null
        ? score
        : (score > bestScore! ? score : bestScore!);
    return SavedStudyExam(
      id: id,
      title: title,
      pageNumbers: pageNumbers,
      questions: questions,
      createdAt: createdAt,
      lastScore: score,
      bestScore: nextBest,
      lastCompletedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'pageNumbers': pageNumbers,
    'createdAt': createdAt.toIso8601String(),
    if (lastScore != null) 'lastScore': lastScore,
    if (bestScore != null) 'bestScore': bestScore,
    if (lastCompletedAt != null)
      'lastCompletedAt': lastCompletedAt!.toIso8601String(),
    'questions': [
      for (final q in questions)
        {
          'id': q.id,
          'chapter_id': q.chapterId,
          'question': q.question,
          'options': q.options,
          'correct_index': q.correctIndex,
          'explanation': q.explanation,
          'sort_order': q.sortOrder,
        },
    ],
  };

  factory SavedStudyExam.fromJson(Map<String, dynamic> map) {
    final rawQuestions = map['questions'];
    final questions = rawQuestions is List
        ? rawQuestions
              .whereType<Map>()
              .map(
                (m) => NovelChapterQuestion.fromMap(
                  Map<String, dynamic>.from(m),
                ),
              )
              .toList()
        : <NovelChapterQuestion>[];
    final rawPages = map['pageNumbers'];
    final pages = rawPages is List
        ? rawPages
              .map((e) => (e as num?)?.toInt())
              .whereType<int>()
              .toList()
        : <int>[];
    return SavedStudyExam(
      id: map['id']?.toString() ?? '',
      title: map['title']?.toString() ?? 'امتحان محفوظ',
      pageNumbers: pages,
      questions: questions,
      createdAt:
          DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      lastScore: (map['lastScore'] as num?)?.toInt(),
      bestScore: (map['bestScore'] as num?)?.toInt(),
      lastCompletedAt: DateTime.tryParse(
        map['lastCompletedAt']?.toString() ?? '',
      ),
    );
  }
}

class SavedStudyExamsSheet extends StatelessWidget {
  const SavedStudyExamsSheet({
    super.key,
    required this.documentTitle,
    required this.exams,
    required this.onOpenExam,
  });

  final String documentTitle;
  final List<SavedStudyExam> exams;
  final ValueChanged<SavedStudyExam> onOpenExam;

  static Future<void> show(
    BuildContext context, {
    required String documentTitle,
    required List<SavedStudyExam> exams,
    required ValueChanged<SavedStudyExam> onOpenExam,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SavedStudyExamsSheet(
        documentTitle: documentTitle,
        exams: exams,
        onOpenExam: onOpenExam,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
                  color: Colors.black12,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.quiz_outlined,
                        color: AppColors.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'الامتحانات المحفوظة والنتائج',
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          Text(
                            documentTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (exams.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24, vertical: 34),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.assignment_outlined,
                        size: 42,
                        color: Color(0xFF94A3B8),
                      ),
                      SizedBox(height: 10),
                      Text(
                        'لا توجد امتحانات محفوظة لهذا الملف بعد.',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF334155),
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'افتح المساعد الذكي واضغط على «امتحان» لإنشاء امتحان وحفظ نتيجتك هنا.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    itemCount: exams.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final exam = exams[index];
                      final hasScore = exam.lastScore != null;
                      final total = exam.totalQuestions;
                      final ratio = (hasScore && total > 0)
                          ? exam.lastScore! / total
                          : 0.0;
                      final scoreColor = !hasScore
                          ? const Color(0xFF64748B)
                          : (ratio >= 0.6
                                ? const Color(0xFF059669)
                                : (ratio >= 0.4
                                      ? const Color(0xFFD97706)
                                      : const Color(0xFFDC2626)));
                      final scoreBg = !hasScore
                          ? const Color(0xFFF1F5F9)
                          : scoreColor.withValues(alpha: 0.12);

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    exam.title,
                                    style: const TextStyle(
                                      fontFamily: 'IBM',
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scoreBg,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    hasScore
                                        ? 'النتيجة: ${exam.lastScore}/$total'
                                        : 'لم يُحل بعد',
                                    style: TextStyle(
                                      fontFamily: 'IBM',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: scoreColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Text(
                                  '${exam.totalQuestions} أسئلة',
                                  style: const TextStyle(
                                    fontFamily: 'IBM',
                                    fontSize: 11.5,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                                if (exam.pageNumbers.isNotEmpty) ...[
                                  const Text(
                                    ' • ',
                                    style: TextStyle(color: Color(0xFF94A3B8)),
                                  ),
                                  Text(
                                    'صفحات: ${exam.pageNumbers.join('، ')}',
                                    style: const TextStyle(
                                      fontFamily: 'IBM',
                                      fontSize: 11.5,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                                if (exam.bestScore != null &&
                                    exam.bestScore != exam.lastScore) ...[
                                  const Text(
                                    ' • ',
                                    style: TextStyle(color: Color(0xFF94A3B8)),
                                  ),
                                  Text(
                                    'أفضل نتيجة: ${exam.bestScore}/$total',
                                    style: const TextStyle(
                                      fontFamily: 'IBM',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF059669),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 10),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: FilledButton.icon(
                                onPressed: () {
                                  Navigator.pop(context);
                                  onOpenExam(exam);
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 7,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 17,
                                ),
                                label: Text(
                                  hasScore ? 'إعادة الامتحان' : 'بدء الامتحان',
                                  style: const TextStyle(
                                    fontFamily: 'IBM',
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
