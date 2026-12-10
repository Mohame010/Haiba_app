import 'dart:async';

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:just_audio/just_audio.dart' as just_audio;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/tts_cache_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../data/novels_repository.dart';
import '../../data/vocabulary_quiz_service.dart';
import '../../domain/novel_entities.dart';
import 'interactive_vocabulary_quiz_screen.dart';
import 'novel_saved_words_screen.dart';
import '../../../study/presentation/screens/quick_word_lookup_screen.dart';

/// Shows an animated AI loading dialog while generating a multi-stage
/// interactive vocabulary exam, then opens it and returns `true` if generated.
Future<VocabularyExamRecord?> generateAndOpenInteractiveVocabularyExam(
  BuildContext context, {
  required Future<List<NovelWord>> Function() loadWords,
}) async {
  final userId = Supabase.instance.client.auth.currentUser?.id;
  if (userId == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('سجّل الدخول أولاً لإنشاء امتحان الكلمات.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
    return null;
  }

  final statusNotifier = ValueNotifier<String>(
    'جاري تجميع كلماتك المحفوظة...',
  );

  var dialogOpen = true;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Dialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24.r),
            ),
            child: Padding(
              padding: EdgeInsets.all(24.w),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 68.w,
                    height: 68.w,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [
                          AppColors.primary.withAlpha(30),
                          const Color(0xFF0EA5E9).withAlpha(25),
                        ],
                      ),
                    ),
                    child: const Center(
                      child: SizedBox(
                        width: 34,
                        height: 34,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 18.h),
                  Text(
                    'الذكاء الاصطناعي يُعد امتحانك ✨',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 8.h),
                  ValueListenableBuilder<String>(
                    valueListenable: statusNotifier,
                    builder: (_, status, _) => AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: Text(
                        status,
                        key: ValueKey(status),
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12.5.sp,
                          color: AppColors.textSecondary,
                          height: 1.45,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  SizedBox(height: 14.h),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6.r),
                    child: const LinearProgressIndicator(
                      minHeight: 4,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ).whenComplete(() => dialogOpen = false),
  );

  try {
    final words = await loadWords();
    final exam = await VocabularyQuizService.instance.generateInteractiveExam(
      userId: userId,
      words: words,
      onStatusChanged: (status) {
        if (dialogOpen) statusNotifier.value = status;
      },
    );

    if (dialogOpen && context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      dialogOpen = false;
    }

    if (!context.mounted) return exam;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => InteractiveVocabularyQuizScreen(
          exam: exam,
          userId: userId,
        ),
      ),
    );
    return exam;
  } catch (error) {
    if (dialogOpen && context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      dialogOpen = false;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تعذر إعداد الامتحان: $error'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    return null;
  } finally {
    statusNotifier.dispose();
  }
}

class VocabularyHubScreen extends StatefulWidget {
  const VocabularyHubScreen({
    super.key,
    this.initialTabIndex = 0,
  });

  final int initialTabIndex;

  @override
  State<VocabularyHubScreen> createState() => _VocabularyHubScreenState();
}

class _VocabularyHubScreenState extends State<VocabularyHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final NovelsRepository _repository = NovelsRepository();
  final just_audio.AudioPlayer _audioPlayer = just_audio.AudioPlayer();

  List<VocabularyExamRecord> _exams = const [];
  bool _loadingExams = true;
  int _wordsRefreshToken = 0;


  String get _userId => Supabase.instance.client.auth.currentUser?.id ?? '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
    unawaited(_loadExams());
  }

  @override
  void dispose() {
    _tabController.dispose();
    unawaited(_audioPlayer.dispose());
    super.dispose();
  }

  Future<void> _loadExams() async {
    if (_userId.isEmpty) {
      if (mounted) setState(() => _loadingExams = false);
      return;
    }
    final list = await VocabularyQuizService.instance.loadExams(userId: _userId);
    if (mounted) {
      setState(() {
        _exams = list;
        _loadingExams = false;
      });
    }
  }

  Future<List<NovelWord>> _loadWordsPage({
    required int offset,
    required int limit,
    String? queryText,
  }) =>
      _repository.loadSavedWords(
        offset: offset,
        limit: limit,
        queryText: queryText,
      );

  Future<void> _pronounceWord(
    String word, {
    String? language,
    VoidCallback? onPlaybackStarted,
  }) =>
      TtsCacheService.instance.pronounce(
        _audioPlayer,
        word,
        language: language,
        onPlaybackStarted: onPlaybackStarted,
      );

  Future<void> _createNewExam() async {
    final generated = await generateAndOpenInteractiveVocabularyExam(
      context,
      loadWords: () => _loadWordsPage(offset: 0, limit: 50),
    );
    if (generated != null && mounted) {
      await _loadExams();
      _tabController.animateTo(1);
    }
  }

  Future<void> _openExistingExam(VocabularyExamRecord exam) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => InteractiveVocabularyQuizScreen(
          exam: exam,
          userId: _userId,
        ),
      ),
    );
    await _loadExams();
  }

  Future<void> _deleteExam(VocabularyExamRecord exam) async {
    await VocabularyQuizService.instance.deleteExam(
      userId: _userId,
      examId: exam.id,
    );
    await _loadExams();
  }

  Future<void> _openAddWordSheet() async {
    if (_userId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('سجّل الدخول أولاً لحفظ الكلمات في قاموسك.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: .92,
        child: QuickWordLookupScreen(
          compact: true,
          onWordSaved: () {
            if (mounted) setState(() => _wordsRefreshToken++);
          },
        ),
      ),
    );
    if (!mounted) return;
    if (_tabController.index != 0) _tabController.animateTo(0);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          title: Text(
            'قاموسي وإمتحناتي',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 17.sp,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          centerTitle: true,
          bottom: PreferredSize(
            preferredSize: Size.fromHeight(60.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20.w, 2.h, 20.w, 10.h),
                      child: Container(
                        height: 46.h,
                        padding: EdgeInsets.all(4.w),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F5F9),
                          borderRadius: BorderRadius.circular(14.r),
                          border: Border.all(
                            color: AppColors.border.withAlpha(110),
                          ),
                        ),
                        child: TabBar(
                          controller: _tabController,
                          dividerColor: Colors.transparent,
                          indicatorSize: TabBarIndicatorSize.tab,
                          splashBorderRadius: BorderRadius.circular(11.r),
                          indicator: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                              colors: [
                                AppColors.primary,
                                AppColors.primary.withAlpha(220),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(11.r),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primary.withAlpha(55),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          labelColor: Colors.white,
                          unselectedLabelColor: AppColors.textSecondary,
                          labelStyle: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w800,
                          ),
                          unselectedLabelStyle: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w600,
                          ),
                          tabs: [
                            Tab(
                              height: 38.h,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.bookmarks_rounded, size: 17),
                                  SizedBox(width: 6.w),
                                  const Text('الكلمات المحفوظة'),
                                ],
                              ),
                            ),
                            Tab(
                              height: 38.h,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.quiz_rounded, size: 17),
                                  SizedBox(width: 6.w),
                                  const Text('إمتحناتي'),
                                  if (_exams.isNotEmpty) ...[
                                    SizedBox(width: 6.w),
                                    AnimatedBuilder(
                                      animation: _tabController,
                                      builder: (context, _) {
                                        final isSelected =
                                            _tabController.index == 1;
                                        return Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 6.w,
                                            vertical: 1.h,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isSelected
                                                ? Colors.white.withAlpha(50)
                                                : AppColors.primary
                                                    .withAlpha(24),
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            '${_exams.length}',
                                            style: TextStyle(
                                              fontFamily: 'IBM',
                                              fontSize: 10.5.sp,
                                              fontWeight: FontWeight.w800,
                                              color: isSelected
                                                  ? Colors.white
                                                  : AppColors.primary,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  height: 1,
                  color: AppColors.border.withAlpha(90),
                ),
              ],
            ),
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _openAddWordSheet,
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          elevation: 4,
          icon: const Icon(Icons.add_rounded),
          label: Text(
            'إضافة كلمة',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: TabBarView(
                controller: _tabController,
                children: [
                  NovelSavedWordsCollection(
                    loadPage: _loadWordsPage,
                    pronounceWord: _pronounceWord,
                    refreshToken: _wordsRefreshToken,
                    onShowMyExams: () => _tabController.animateTo(1),
                    onExamGenerated: () {
                      unawaited(_loadExams());
                      _tabController.animateTo(1);
                    },
                  ),
                  _buildMyExamsTab(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMyExamsTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 8.h),
          child: SizedBox(
            height: 48.h,
            child: FilledButton.icon(
              onPressed: _createNewExam,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14.r),
                ),
              ),
              icon: const Icon(Icons.auto_awesome_rounded),
              label: Text(
                'إنشاء امتحان ذكي جديد (سامعني ؟ + سياق + جمل)',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: _loadingExams
              ? const Center(child: CircularProgressIndicator())
              : _exams.isEmpty
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.all(28.w),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 72.w,
                              height: 72.w,
                              decoration: BoxDecoration(
                                color: AppColors.primary.withAlpha(16),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.psychology_alt_rounded,
                                size: 36.sp,
                                color: AppColors.primary,
                              ),
                            ),
                            SizedBox(height: 14.h),
                            Text(
                              'لا توجد امتحانات محفوظة بعد',
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 15.5.sp,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            SizedBox(height: 6.h),
                            Text(
                              'أنشئ امتحانك الأول بالذكاء الاصطناعي وتدرّب مع لعبة "سامعني ؟" وتكوين الجمل!',
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 12.5.sp,
                                color: AppColors.textSecondary,
                                height: 1.5,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadExams,
                      child: ListView.separated(
                        padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 24.h),
                        itemCount: _exams.length,
                        separatorBuilder: (_, _) => SizedBox(height: 12.h),
                        itemBuilder: (context, index) {
                          final exam = _exams[index];
                          return _ExamRecordCard(
                            exam: exam,
                            onTap: () => _openExistingExam(exam),
                            onDelete: () => _deleteExam(exam),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }
}

class _ExamRecordCard extends StatelessWidget {
  const _ExamRecordCard({
    required this.exam,
    required this.onTap,
    required this.onDelete,
  });

  final VocabularyExamRecord exam;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final hasAttempt = exam.attemptsCount > 0 && exam.lastScore != null;
    final best = exam.bestScore ?? 0;
    final total = exam.totalQuestions;
    final pct = total > 0 ? ((best / total) * 100).round() : 0;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18.r),
        child: Container(
          padding: EdgeInsets.all(16.w),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18.r),
            border: Border.all(color: AppColors.border.withAlpha(100)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(8),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 48.w,
                height: 48.w,
                decoration: BoxDecoration(
                  color: hasAttempt
                      ? const Color(0xFF10B981).withAlpha(20)
                      : AppColors.primary.withAlpha(20),
                  borderRadius: BorderRadius.circular(14.r),
                ),
                child: Icon(
                  hasAttempt
                      ? Icons.workspace_premium_rounded
                      : Icons.play_lesson_rounded,
                  color: hasAttempt
                      ? const Color(0xFF10B981)
                      : AppColors.primary,
                  size: 24.sp,
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      exam.title,
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      hasAttempt
                          ? 'أفضل درجة: $best / $total ($pct%) • ${exam.attemptsCount} محاولة'
                          : 'جاهز للبدء • يتضمن لعبة سامعني ؟ وتحدي الجمل',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11.5.sp,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onDelete,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.textMuted,
                  size: 20.sp,
                ),
                tooltip: 'حذف الامتحان',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

