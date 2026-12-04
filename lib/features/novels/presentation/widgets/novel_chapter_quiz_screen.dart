import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../domain/novel_entities.dart';
import 'novel_icons.dart';

class NovelChapterQuizDraft {
  const NovelChapterQuizDraft({
    required this.chapterId,
    required this.currentIndex,
    required this.selectedAnswers,
    required this.revealedHints,
    required this.showSummary,
  });

  final String chapterId;
  final int currentIndex;
  final Map<int, int> selectedAnswers;
  final Set<int> revealedHints;
  final bool showSummary;
}

class NovelEvidenceJumpRequest {
  const NovelEvidenceJumpRequest({
    required this.chapter,
    required this.evidenceText,
    required this.draft,
  });

  final NovelChapter chapter;
  final String evidenceText;
  final NovelChapterQuizDraft draft;
}

class NovelChapterQuizScreen extends StatefulWidget {
  const NovelChapterQuizScreen({
    super.key,
    required this.novelTitle,
    required this.chapter,
    required this.onCompleted,
    this.initialDraft,
    this.onRestart,
  });

  final String novelTitle;
  final NovelChapter chapter;
  final ValueChanged<NovelChapterQuizResult> onCompleted;
  final NovelChapterQuizDraft? initialDraft;
  final VoidCallback? onRestart;

  static Future<NovelEvidenceJumpRequest?> open(
    BuildContext context, {
    required String novelTitle,
    required NovelChapter chapter,
    required ValueChanged<NovelChapterQuizResult> onCompleted,
    NovelChapterQuizDraft? initialDraft,
    VoidCallback? onRestart,
  }) {
    return Navigator.of(context).push<NovelEvidenceJumpRequest>(
      MaterialPageRoute<NovelEvidenceJumpRequest>(
        builder: (_) => NovelChapterQuizScreen(
          novelTitle: novelTitle,
          chapter: chapter,
          onCompleted: onCompleted,
          initialDraft: initialDraft,
          onRestart: onRestart,
        ),
      ),
    );
  }

  @override
  State<NovelChapterQuizScreen> createState() => _NovelChapterQuizScreenState();
}

class _NovelChapterQuizScreenState extends State<NovelChapterQuizScreen> {
  late int _currentIndex;
  late final Map<int, int> _selectedAnswers;
  late final Set<int> _revealedHints;
  late bool _showSummary;

  @override
  void initState() {
    super.initState();
    final draft = widget.initialDraft;
    final maxIndex = widget.chapter.questions.isEmpty
        ? 0
        : widget.chapter.questions.length - 1;
    _currentIndex = draft != null ? draft.currentIndex.clamp(0, maxIndex) : 0;
    _selectedAnswers = Map<int, int>.from(draft?.selectedAnswers ?? const {});
    _revealedHints = Set<int>.from(draft?.revealedHints ?? const {});
    _showSummary = draft?.showSummary ?? false;
  }

  List<NovelChapterQuestion> get _questions => widget.chapter.questions;

  void _selectOption(int optionIndex) {
    if (_selectedAnswers.containsKey(_currentIndex)) return;
    setState(() {
      _selectedAnswers[_currentIndex] = optionIndex;
    });
  }

  void _nextQuestion() {
    if (_currentIndex + 1 < _questions.length) {
      setState(() => _currentIndex++);
      return;
    }
    final correctCount = _computeCorrectCount();
    widget.onCompleted(
      NovelChapterQuizResult(
        chapterId: widget.chapter.id,
        correctCount: correctCount,
        totalCount: _questions.length,
        updatedAt: DateTime.now(),
      ),
    );
    setState(() => _showSummary = true);
  }

  void _restartQuiz() {
    widget.onRestart?.call();
    setState(() {
      _currentIndex = 0;
      _selectedAnswers.clear();
      _revealedHints.clear();
      _showSummary = false;
    });
  }

  int _computeCorrectCount() {
    var correct = 0;
    for (var i = 0; i < _questions.length; i++) {
      if (_selectedAnswers[i] == _questions[i].correctIndex) {
        correct++;
      }
    }
    return correct;
  }

  void _jumpToEvidence(String evidenceText) {
    Navigator.of(context).pop(
      NovelEvidenceJumpRequest(
        chapter: widget.chapter,
        evidenceText: evidenceText,
        draft: NovelChapterQuizDraft(
          chapterId: widget.chapter.id,
          currentIndex: _currentIndex,
          selectedAnswers: Map<int, int>.from(_selectedAnswers),
          revealedHints: Set<int>.from(_revealedHints),
          showSummary: _showSummary,
        ),
      ),
    );
  }

  String _questionTypeLabel(String type) => switch (type.toLowerCase()) {
    'quote' => 'تحليل اقتباس',
    'tf' || 'true_false' => 'صح أم خطأ',
    _ => 'سؤال فهم',
  };

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF0F172A),
          elevation: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'اختبار الفصل ${widget.chapter.order}',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                widget.chapter.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 11.sp,
                  color: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
        body: SafeArea(
          child: _questions.isEmpty
              ? _buildNoQuestions()
              : _showSummary
              ? _buildSummaryView()
              : _buildQuestionView(),
        ),
      ),
    );
  }

  Widget _buildNoQuestions() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60.w,
              height: 60.w,
              decoration: BoxDecoration(
                color: const Color(0xFFEDE9FE),
                borderRadius: BorderRadius.circular(18.r),
              ),
              child: const Center(
                child: NovelIcon(
                  NovelIconKind.quizRounded,
                  color: Color(0xFF6D28D9),
                  size: 30,
                ),
              ),
            ),
            SizedBox(height: 14.h),
            Text(
              'لم تُضف أسئلة لهذا الفصل بعد',
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 15.sp,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF0F172A),
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              'يمكنك قراءة ملخص الفصل أو متابعة القراءة، وستظهر أسئلة المراجعة هنا فور إضافتها.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 12.5.sp,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuestionView() {
    final question = _questions[_currentIndex];
    final selected = _selectedAnswers[_currentIndex];
    final hasAnswered = selected != null;
    final hintRevealed = _revealedHints.contains(_currentIndex);
    final hasEvidence =
        question.evidenceText != null &&
        question.evidenceText!.trim().isNotEmpty;
    final hasExplanation = question.explanation.trim().isNotEmpty;
    final progress = (_currentIndex + 1) / _questions.length;

    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: EdgeInsets.fromLTRB(18.w, 8.h, 18.w, 14.h),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'السؤال ${_currentIndex + 1} من ${_questions.length}',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF334155),
                    ),
                  ),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 9.w,
                      vertical: 3.h,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE9FE),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _questionTypeLabel(question.questionType),
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF6D28D9),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 8.h),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 6.h,
                  backgroundColor: const Color(0xFFE2E8F0),
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFF6D28D9),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(18.w, 16.h, 18.w, 24.h),
            children: [
              Container(
                padding: EdgeInsets.all(18.w),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18.r),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Text(
                  question.question,
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 15.5.sp,
                    height: 1.55,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF0F172A),
                  ),
                ),
              ),
              SizedBox(height: 14.h),
              for (var i = 0; i < question.options.length; i++)
                Padding(
                  padding: EdgeInsets.only(bottom: 10.h),
                  child: _OptionTile(
                    index: i,
                    text: question.options[i],
                    isSelected: selected == i,
                    isCorrect: i == question.correctIndex,
                    showResult: hasAnswered,
                    onTap: () => _selectOption(i),
                  ),
                ),
              if (!hasAnswered && (hasEvidence || hasExplanation))
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () =>
                        setState(() => _revealedHints.add(_currentIndex)),
                    icon: const NovelIcon(
                      NovelIconKind.lightbulbOutlineRounded,
                      size: 18,
                      color: Color(0xFFD97706),
                    ),
                    label: Text(
                      hintRevealed
                          ? 'تم إظهار الدليل'
                          : 'غير متأكد من الإجابة؟ أظهر التلميح ومكانها في الرواية',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFB45309),
                      ),
                    ),
                  ),
                ),
              if ((hasAnswered || hintRevealed) &&
                  (hasExplanation || hasEvidence))
                Container(
                  margin: EdgeInsets.only(top: 6.h),
                  padding: EdgeInsets.all(14.w),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(16.r),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const NovelIcon(
                            NovelIconKind.lightbulbOutlineRounded,
                            size: 18,
                            color: Color(0xFFB45309),
                          ),
                          SizedBox(width: 6.w),
                          Text(
                            hasAnswered ? 'التوضيح والدليل من النص' : 'تلميح',
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF92400E),
                            ),
                          ),
                        ],
                      ),
                      if (hasExplanation && hasAnswered) ...[
                        SizedBox(height: 6.h),
                        Text(
                          question.explanation,
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 12.5.sp,
                            height: 1.5,
                            color: const Color(0xFF78350F),
                          ),
                        ),
                      ],
                      if (hasEvidence) ...[
                        SizedBox(height: 10.h),
                        Container(
                          padding: EdgeInsets.all(10.w),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(10.r),
                            border: Border.all(color: const Color(0xFFFCD34D)),
                          ),
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              '"${question.evidenceText!.trim()}"',
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                height: 1.45,
                                fontStyle: FontStyle.italic,
                                color: const Color(0xFF334155),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: 10.h),
                        ElevatedButton.icon(
                          onPressed: () =>
                              _jumpToEvidence(question.evidenceText!.trim()),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F172A),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: EdgeInsets.symmetric(vertical: 11.h),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12.r),
                            ),
                          ),
                          icon: const NovelIcon(
                            NovelIconKind.gpsFixedRounded,
                            size: 17,
                            color: Colors.white,
                          ),
                          label: Text(
                            'أظهر مكان الإجابة في الرواية',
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
                ),
            ],
          ),
        ),
        if (hasAnswered)
          Container(
            padding: EdgeInsets.fromLTRB(18.w, 12.h, 18.w, 16.h),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _nextQuestion,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6D28D9),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: EdgeInsets.symmetric(vertical: 13.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14.r),
                  ),
                ),
                child: Text(
                  _currentIndex + 1 < _questions.length
                      ? 'السؤال التالي'
                      : 'عرض النتيجة النهائية',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSummaryView() {
    final correct = _computeCorrectCount();
    final total = _questions.length;
    final percent = total == 0 ? 0 : ((correct / total) * 100).round();
    final accent = percent >= 80
        ? const Color(0xFF059669)
        : percent >= 50
        ? const Color(0xFFD97706)
        : const Color(0xFFE11D48);
    final verdict = percent >= 80
        ? 'أداء ممتاز، الفصل جاهز للامتحان'
        : percent >= 50
        ? 'مستوى جيد، راجع النقاط الفائتة من النص'
        : 'تحتاج لمراجعة سريعة لهذا الفصل قبل الامتحان';

    final missed = <int>[];
    for (var i = 0; i < _questions.length; i++) {
      if (_selectedAnswers[i] != _questions[i].correctIndex) {
        missed.add(i);
      }
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(18.w, 20.h, 18.w, 28.h),
      children: [
        Container(
          padding: EdgeInsets.all(22.w),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22.r),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            children: [
              Container(
                width: 76.w,
                height: 76.w,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    '$percent%',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 22.sp,
                      fontWeight: FontWeight.w900,
                      color: accent,
                    ),
                  ),
                ),
              ),
              SizedBox(height: 14.h),
              Text(
                '$correct من $total إجابات صحيحة',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 17.sp,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF0F172A),
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                verdict,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 13.sp,
                  color: const Color(0xFF64748B),
                ),
              ),
              SizedBox(height: 18.h),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _restartQuiz,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF334155),
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        padding: EdgeInsets.symmetric(vertical: 12.h),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.r),
                        ),
                      ),
                      child: Text(
                        'إعادة الاختبار',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6D28D9),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: EdgeInsets.symmetric(vertical: 12.h),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.r),
                        ),
                      ),
                      child: Text(
                        'العودة للرواية',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (missed.isNotEmpty) ...[
          SizedBox(height: 20.h),
          Text(
            'الأسئلة التي تحتاج مراجعة (${missed.length})',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF0F172A),
            ),
          ),
          SizedBox(height: 10.h),
          for (final idx in missed) ...[
            Builder(
              builder: (_) {
                final q = _questions[idx];
                final hasEvidence =
                    q.evidenceText != null && q.evidenceText!.trim().isNotEmpty;
                return Container(
                  margin: EdgeInsets.only(bottom: 10.h),
                  padding: EdgeInsets.all(14.w),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16.r),
                    border: Border.all(color: const Color(0xFFFECDD3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        q.question,
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 13.5.sp,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      SizedBox(height: 6.h),
                      Text(
                        'الإجابة الصحيحة: ${q.options[q.correctIndex]}',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF059669),
                        ),
                      ),
                      if (q.explanation.isNotEmpty) ...[
                        SizedBox(height: 4.h),
                        Text(
                          q.explanation,
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 12.sp,
                            color: const Color(0xFF475569),
                          ),
                        ),
                      ],
                      if (hasEvidence) ...[
                        SizedBox(height: 10.h),
                        OutlinedButton.icon(
                          onPressed: () =>
                              _jumpToEvidence(q.evidenceText!.trim()),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF0F172A),
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10.r),
                            ),
                          ),
                          icon: const NovelIcon(
                            NovelIconKind.gpsFixedRounded,
                            size: 16,
                            color: Color(0xFF0F172A),
                          ),
                          label: Text(
                            'اذهب لمكان الإجابة في النص',
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ],
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.index,
    required this.text,
    required this.isSelected,
    required this.isCorrect,
    required this.showResult,
    required this.onTap,
  });

  final int index;
  final String text;
  final bool isSelected;
  final bool isCorrect;
  final bool showResult;
  final VoidCallback onTap;

  static const _letters = ['أ', 'ب', 'ج', 'د', 'هـ', 'و'];

  @override
  Widget build(BuildContext context) {
    final letter = index < _letters.length ? _letters[index] : '${index + 1}';

    Color bg = Colors.white;
    Color border = const Color(0xFFE2E8F0);
    Color badgeBg = const Color(0xFFF1F5F9);
    Color badgeFg = const Color(0xFF475569);
    NovelIconKind? trailingIcon;
    Color? trailingColor;

    if (showResult) {
      if (isCorrect) {
        bg = const Color(0xFFECFDF5);
        border = const Color(0xFF10B981);
        badgeBg = const Color(0xFF10B981);
        badgeFg = Colors.white;
        trailingIcon = NovelIconKind.checkCircleOutlineRounded;
        trailingColor = const Color(0xFF059669);
      } else if (isSelected) {
        bg = const Color(0xFFFFF1F2);
        border = const Color(0xFFF43F5E);
        badgeBg = const Color(0xFFF43F5E);
        badgeFg = Colors.white;
        trailingIcon = NovelIconKind.errorOutlineRounded;
        trailingColor = const Color(0xFFE11D48);
      }
    }

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14.r),
      child: InkWell(
        onTap: showResult ? null : onTap,
        borderRadius: BorderRadius.circular(14.r),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 13.h),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14.r),
            border: Border.all(
              color: border,
              width: showResult && (isCorrect || isSelected) ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 28.w,
                height: 28.w,
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(8.r),
                ),
                child: Center(
                  child: Text(
                    letter,
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                      color: badgeFg,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 13.5.sp,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF0F172A),
                  ),
                ),
              ),
              if (trailingIcon != null) ...[
                SizedBox(width: 8.w),
                NovelIcon(trailingIcon, size: 20, color: trailingColor),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
