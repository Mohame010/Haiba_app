import 'dart:async';
import 'dart:io';

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:just_audio/just_audio.dart' as just_audio;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../data/tiny_voca/tiny_voca_tts_engine.dart';
import '../../data/vocabulary_quiz_service.dart';

class InteractiveVocabularyQuizScreen extends StatefulWidget {
  const InteractiveVocabularyQuizScreen({
    super.key,
    required this.exam,
    required this.userId,
  });

  final VocabularyExamRecord exam;
  final String userId;

  @override
  State<InteractiveVocabularyQuizScreen> createState() =>
      _InteractiveVocabularyQuizScreenState();
}

class _InteractiveVocabularyQuizScreenState
    extends State<InteractiveVocabularyQuizScreen>
    with SingleTickerProviderStateMixin {
  final TinyVocaTtsEngine _ttsEngine = TinyVocaTtsEngine();
  final just_audio.AudioPlayer _audioPlayer = just_audio.AudioPlayer();
  final TextEditingController _textController = TextEditingController();
  late final AnimationController _pulseController;

  int _currentIndex = 0;
  int _correctCount = 0;
  int _streak = 0;
  int _bestStreak = 0;

  bool _isAnswered = false;
  bool _isCurrentCorrect = false;
  int? _selectedOptionIndex;
  SentenceEvaluationResult? _sentenceResult;
  bool _isEvaluatingSentence = false;

  bool _isSynthesizing = false;
  bool _isPlayingAudio = false;
  double? _modelDownloadProgress;
  double _speechSpeed = 1.0;
  bool _showHint = false;
  bool _isCompleted = false;
  int _earnedPoints = 0;
  bool _showAnswerNotice = false;
  Timer? _answerNoticeTimer;

  final Map<String, String> _cachedWavPaths = {};

  VocabularyInteractiveQuestion get _question =>
      widget.exam.questions[_currentIndex];

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _audioPlayer.playerStateStream.listen((state) {
      if (!mounted) return;
      final playing =
          state.playing &&
          state.processingState != just_audio.ProcessingState.completed;
      if (_isPlayingAudio != playing) {
        setState(() => _isPlayingAudio = playing);
        if (playing) {
          _pulseController.repeat(reverse: true);
        } else {
          _pulseController.stop();
          _pulseController.value = 0;
        }
      }
    });
    _autoPlayIfListeningQuestion();
  }

  @override
  void dispose() {
    _answerNoticeTimer?.cancel();
    _pulseController.dispose();
    _textController.dispose();
    unawaited(_audioPlayer.dispose());
    _ttsEngine.dispose();
    super.dispose();
  }

  bool get _isListeningQuestion =>
      _question.kind == VocabularyQuestionKind.listenType ||
      _question.kind == VocabularyQuestionKind.listenChoose ||
      _question.kind == VocabularyQuestionKind.listenMeaning;

  void _autoPlayIfListeningQuestion() {
    if (_isListeningQuestion) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_speakCurrentWord());
      });
    }
  }

  Future<void> _speakCurrentWord({String? customText}) async {
    final text = (customText ?? _question.word).trim();
    if (text.isEmpty || _isSynthesizing) return;

    setState(() {
      _isSynthesizing = true;
      _modelDownloadProgress = null;
    });

    try {
      final cacheKey = '${text.toLowerCase()}_$_speechSpeed';
      var wavPath = _cachedWavPaths[cacheKey];
      if (wavPath == null || !await File(wavPath).exists()) {
        final synth = await _ttsEngine.synthesize(
          text,
          speed: _speechSpeed,
          onModelDownloadProgress: (p) {
            if (mounted) {
              setState(() => _modelDownloadProgress = p < 0.99 ? p : null);
            }
          },
        );
        final tempDir = await getTemporaryDirectory();
        final safeName = text.toLowerCase().replaceAll(
          RegExp(r'[^a-z0-9]'),
          '_',
        );
        final file = File(
          '${tempDir.path}${Platform.pathSeparator}tv_${safeName}_${DateTime.now().millisecondsSinceEpoch}.wav',
        );
        await file.writeAsBytes(synth.wavBytes, flush: true);
        wavPath = file.path;
        _cachedWavPaths[cacheKey] = wavPath;
      }

      if (!mounted) return;
      setState(() {
        _isSynthesizing = false;
        _modelDownloadProgress = null;
      });
      await _audioPlayer.setFilePath(wavPath);
      await _audioPlayer.play();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSynthesizing = false;
        _modelDownloadProgress = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تعذر تشغيل النطق حاليًا: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _normalizeArabic(String input) {
    return input
        .trim()
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '') // tashkeel
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), ' ')
        .toLowerCase();
  }

  void _recordAnswer(bool isCorrect) {
    _answerNoticeTimer?.cancel();
    setState(() {
      _isAnswered = true;
      _isCurrentCorrect = isCorrect;
      _showAnswerNotice = true;
      if (isCorrect) {
        _correctCount++;
        _streak++;
        if (_streak > _bestStreak) _bestStreak = _streak;
      } else {
        _streak = 0;
      }
    });
    _answerNoticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showAnswerNotice = false);
    });
  }

  void _submitMcq(int index) {
    if (_isAnswered) return;
    setState(() => _selectedOptionIndex = index);
    _recordAnswer(index == _question.correctIndex);
  }

  void _submitTypedWord() {
    if (_isAnswered) return;
    final typed = _textController.text.trim().toLowerCase();
    if (typed.isEmpty) return;
    final target = _question.word.trim().toLowerCase();
    _recordAnswer(typed == target);
  }

  void _submitTypedMeaning() {
    if (_isAnswered) return;
    final typed = _normalizeArabic(_textController.text);
    if (typed.isEmpty) return;
    final accepted = _question.acceptedAnswers
        .map(_normalizeArabic)
        .where((a) => a.isNotEmpty)
        .toList();
    final fullMeaning = _normalizeArabic(_question.arabicMeaning);
    final isMatch =
        typed == fullMeaning ||
        accepted.any(
          (ans) => ans == typed || (typed.length >= 3 && ans.contains(typed)),
        );
    _recordAnswer(isMatch);
  }

  Future<void> _submitUserSentence() async {
    if (_isAnswered || _isEvaluatingSentence) return;
    final sentence = _textController.text.trim();
    if (sentence.isEmpty) return;
    setState(() => _isEvaluatingSentence = true);
    final result = await VocabularyQuizService.instance.evaluateUserSentence(
      targetWord: _question.word,
      arabicMeaning: _question.arabicMeaning,
      userSentence: sentence,
    );
    if (!mounted) return;
    setState(() {
      _isEvaluatingSentence = false;
      _sentenceResult = result;
    });
    _recordAnswer(result.isCorrect);
  }

  Future<void> _nextQuestion() async {
    _answerNoticeTimer?.cancel();
    if (_currentIndex + 1 < widget.exam.questions.length) {
      setState(() {
        _showAnswerNotice = false;
        _currentIndex++;
        _isAnswered = false;
        _isCurrentCorrect = false;
        _selectedOptionIndex = null;
        _sentenceResult = null;
        _showHint = false;
        _textController.clear();
      });
      _autoPlayIfListeningQuestion();
    } else {
      final res = await VocabularyQuizService.instance.saveExamResult(
        userId: widget.userId,
        examId: widget.exam.id,
        correctCount: _correctCount,
        totalCount: widget.exam.questions.length,
      );
      if (!mounted) return;
      setState(() {
        _showAnswerNotice = false;
        _isCompleted = true;
        _earnedPoints = res.points;
      });
    }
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
          leading: Padding(
            padding: EdgeInsets.all(8.w),
            child: Material(
              color: const Color(0xFFF1F5F9),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => Navigator.of(context).pop(_isCompleted),
                child: const Icon(
                  Icons.close_rounded,
                  color: AppColors.textPrimary,
                  size: 20,
                ),
              ),
            ),
          ),
          title: Text(
            widget.exam.title,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 15.sp,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          centerTitle: true,
          actions: [
            if (!_isCompleted && _streak > 1)
              Container(
                margin: EdgeInsets.only(left: 12.w),
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFEF3C7), Color(0xFFFDE68A)],
                  ),
                  borderRadius: BorderRadius.circular(20.r),
                  border: Border.all(color: const Color(0xFFF59E0B)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.local_fire_department_rounded,
                      color: Color(0xFFD97706),
                      size: 16,
                    ),
                    SizedBox(width: 3.w),
                    Text(
                      '$_streak',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFFB45309),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        body: Stack(
          children: [
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: _isCompleted
                      ? _buildCompletionView()
                      : _buildQuizBody(),
                ),
              ),
            ),
            if (_showAnswerNotice && !_isCompleted)
              Positioned(
                top: MediaQuery.paddingOf(context).top + 12.h,
                left: 20.w,
                right: 20.w,
                child: IgnorePointer(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: _buildAnswerNotice(),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuizBody() {
    final total = widget.exam.questions.length;
    final progress = (_currentIndex + 1) / total;

    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 14.h),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Text(
                        'السؤال ${_currentIndex + 1}',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        ' من $total',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 11.w,
                      vertical: 5.h,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withAlpha(18),
                      borderRadius: BorderRadius.circular(12.r),
                      border: Border.all(
                        color: AppColors.primary.withAlpha(45),
                      ),
                    ),
                    child: Text(
                      _question.kind.badgeLabel,
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 10.h),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: progress),
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  builder: (_, val, _) => LinearProgressIndicator(
                    value: val,
                    minHeight: 8.h,
                    backgroundColor: const Color(0xFFE2E8F0),
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(height: 1, color: AppColors.border.withAlpha(100)),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0.04, 0),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            ),
            child: SingleChildScrollView(
              key: ValueKey(_question.id),
              padding: EdgeInsets.fromLTRB(20.w, 18.h, 20.w, 24.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildQuestionCard(),
                  SizedBox(height: 16.h),
                  if (_isAnswered) _buildFeedbackCard(),
                ],
              ),
            ),
          ),
        ),
        if (_isAnswered)
          Padding(
            padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 16.h),
            child: SizedBox(
              width: double.infinity,
              height: 50.h,
              child: FilledButton.icon(
                onPressed: _nextQuestion,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16.r),
                  ),
                ),
                icon: Icon(
                  _currentIndex + 1 < total
                      ? Icons.arrow_forward_rounded
                      : Icons.celebration_rounded,
                ),
                label: Text(
                  _currentIndex + 1 < total
                      ? 'السؤال التالي'
                      : 'عرض النتيجة النهائية',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  IconData get _stageIcon {
    if (_isListeningQuestion) return Icons.headphones_rounded;
    if (_question.kind == VocabularyQuestionKind.contextMeaning) {
      return Icons.menu_book_rounded;
    }
    return Icons.edit_note_rounded;
  }

  Widget _buildQuestionCard() {
    return Container(
      padding: EdgeInsets.all(20.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24.r),
        border: Border.all(color: AppColors.border.withAlpha(110)),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withAlpha(16),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40.w,
                height: 40.w,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.primary.withAlpha(28),
                      AppColors.primaryDark.withAlpha(18),
                    ],
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                  ),
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Icon(_stageIcon, color: AppColors.primary, size: 21.sp),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _question.kind.stageTitle,
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      _question.promptArabic,
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 12.5.sp,
                        color: AppColors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 18.h),
          if (_isListeningQuestion) _buildListeningStage(),
          if (_question.kind == VocabularyQuestionKind.contextMeaning)
            _buildContextSentenceStage(),
          if (_question.kind == VocabularyQuestionKind.writeSentence)
            _buildWriteSentenceStage(),
        ],
      ),
    );
  }

  Widget _buildListeningStage() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Audio Player Hero for "سامعني ؟"
        Container(
          padding: EdgeInsets.symmetric(vertical: 20.h, horizontal: 16.w),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppColors.primary.withAlpha(18),
                const Color(0xFF0EA5E9).withAlpha(14),
              ],
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
            ),
            borderRadius: BorderRadius.circular(20.r),
            border: Border.all(color: AppColors.primary.withAlpha(40)),
          ),
          child: Column(
            children: [
              AnimatedBuilder(
                animation: _pulseController,
                builder: (_, child) {
                  final scale = 1.0 + (_pulseController.value * 0.12);
                  return Transform.scale(scale: scale, child: child);
                },
                child: GestureDetector(
                  onTap: () => unawaited(_speakCurrentWord()),
                  child: Container(
                    width: 72.w,
                    height: 72.w,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [AppColors.primary, Color(0xFF0284C7)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withAlpha(70),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: _isSynthesizing
                        ? const Padding(
                            padding: EdgeInsets.all(20),
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.5,
                            ),
                          )
                        : Icon(
                            _isPlayingAudio
                                ? Icons.graphic_eq_rounded
                                : Icons.volume_up_rounded,
                            color: Colors.white,
                            size: 34.sp,
                          ),
                  ),
                ),
              ),
              SizedBox(height: 10.h),
              Text(
                _modelDownloadProgress != null
                    ? 'جاري تجهيز نموذج الصوت (${(_modelDownloadProgress! * 100).round()}%)...'
                    : _isSynthesizing
                    ? 'جاري توليد النطق...'
                    : 'اضغط للاستماع مرة أخرى',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
              SizedBox(height: 10.h),
              Container(
                padding: EdgeInsets.all(4.w),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14.r),
                  border: Border.all(color: AppColors.border.withAlpha(130)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SpeedPill(
                      label: 'بطيء 0.75x',
                      selected: _speechSpeed == 0.75,
                      onTap: () {
                        setState(() => _speechSpeed = 0.75);
                        unawaited(_speakCurrentWord());
                      },
                    ),
                    SizedBox(width: 4.w),
                    _SpeedPill(
                      label: 'عادي 1.0x',
                      selected: _speechSpeed == 1.0,
                      onTap: () {
                        setState(() => _speechSpeed = 1.0);
                        unawaited(_speakCurrentWord());
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 18.h),
        if (_question.kind == VocabularyQuestionKind.listenChoose)
          _buildOptionsList(isEnglishOptions: true)
        else ...[
          if (_question.kind == VocabularyQuestionKind.listenType &&
              !_isAnswered)
            Padding(
              padding: EdgeInsets.only(bottom: 8.h),
              child: Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  onTap: () => setState(() => _showHint = !_showHint),
                  borderRadius: BorderRadius.circular(12.r),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 12.w,
                      vertical: 6.h,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(12.r),
                      border: Border.all(
                        color: const Color(0xFFF59E0B).withAlpha(140),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.lightbulb_outline_rounded,
                          size: 16,
                          color: Color(0xFFD97706),
                        ),
                        SizedBox(width: 6.w),
                        Text(
                          _showHint
                              ? 'تبدأ بـ "${_question.word[0].toUpperCase()}" (${_question.word.length} حروف)'
                              : 'تلميح',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF92400E),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          TextField(
            controller: _textController,
            enabled: !_isAnswered,
            cursorColor: AppColors.primary,
            textDirection: _question.kind == VocabularyQuestionKind.listenType
                ? TextDirection.ltr
                : TextDirection.rtl,
            textAlign: _question.kind == VocabularyQuestionKind.listenType
                ? TextAlign.center
                : TextAlign.right,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 16.sp,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: _question.kind == VocabularyQuestionKind.listenType
                  ? 'Type the English word here...'
                  : 'اكتب معنى الكلمة بالعربية...',
              hintStyle: TextStyle(
                fontFamily: 'IBM',
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w500,
                color: AppColors.textMuted,
              ),
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 16.w,
                vertical: 15.h,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14.r),
                borderSide: BorderSide(color: AppColors.border.withAlpha(140)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14.r),
                borderSide: BorderSide(color: AppColors.border.withAlpha(140)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14.r),
                borderSide: const BorderSide(
                  color: AppColors.primary,
                  width: 1.6,
                ),
              ),
              disabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14.r),
                borderSide: BorderSide(color: AppColors.border.withAlpha(100)),
              ),
            ),
            onSubmitted: (_) {
              if (_question.kind == VocabularyQuestionKind.listenType) {
                _submitTypedWord();
              } else {
                _submitTypedMeaning();
              }
            },
          ),
          if (!_isAnswered) ...[
            SizedBox(height: 12.h),
            SizedBox(
              height: 48.h,
              child: FilledButton(
                onPressed: _question.kind == VocabularyQuestionKind.listenType
                    ? _submitTypedWord
                    : _submitTypedMeaning,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14.r),
                  ),
                ),
                child: Text(
                  'تحقق من الإجابة',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildContextSentenceStage() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.all(16.w),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(color: AppColors.border.withAlpha(110)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: () => unawaited(
                      _speakCurrentWord(customText: _question.sentence),
                    ),
                    icon: const Icon(
                      Icons.volume_up_rounded,
                      color: AppColors.primary,
                    ),
                    tooltip: 'استمع للجملة',
                  ),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 10.w,
                      vertical: 4.h,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withAlpha(20),
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                    child: Text(
                      _question.word,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 8.h),
              _buildHighlightedSentence(_question.sentence, _question.word),
            ],
          ),
        ),
        SizedBox(height: 16.h),
        _buildOptionsList(isEnglishOptions: false),
      ],
    );
  }

  Widget _buildHighlightedSentence(String sentence, String targetWord) {
    final lowerSentence = sentence.toLowerCase();
    final lowerTarget = targetWord.toLowerCase().trim();
    final idx = lowerSentence.indexOf(lowerTarget);
    if (idx == -1) {
      return Text(
        sentence,
        textDirection: TextDirection.ltr,
        style: TextStyle(
          fontFamily: 'IBM',
          fontSize: 15.5.sp,
          height: 1.6,
          color: AppColors.textPrimary,
        ),
      );
    }
    final before = sentence.substring(0, idx);
    final match = sentence.substring(idx, idx + lowerTarget.length);
    final after = sentence.substring(idx + lowerTarget.length);
    return RichText(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        style: TextStyle(
          fontFamily: 'IBM',
          fontSize: 15.5.sp,
          height: 1.6,
          color: AppColors.textPrimary,
        ),
        children: [
          TextSpan(text: before),
          TextSpan(
            text: match,
            style: TextStyle(
              fontWeight: FontWeight.w900,
              color: AppColors.primary,
              backgroundColor: AppColors.primary.withAlpha(28),
            ),
          ),
          TextSpan(text: after),
        ],
      ),
    );
  }

  Widget _buildWriteSentenceStage() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.all(14.w),
          decoration: BoxDecoration(
            color: AppColors.primary.withAlpha(14),
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(color: AppColors.primary.withAlpha(45)),
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: () => unawaited(_speakCurrentWord()),
                icon: const Icon(
                  Icons.volume_up_rounded,
                  color: AppColors.primary,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _question.word,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 18.sp,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      _question.arabicMeaning,
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 13.sp,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 14.h),
        TextField(
          controller: _textController,
          enabled: !_isAnswered && !_isEvaluatingSentence,
          maxLines: 3,
          cursorColor: AppColors.primary,
          textDirection: TextDirection.ltr,
          style: TextStyle(
            fontFamily: 'IBM',
            fontSize: 15.sp,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
            height: 1.5,
          ),
          decoration: InputDecoration(
            hintText: 'Write an English sentence using "${_question.word}"...',
            hintTextDirection: TextDirection.ltr,
            hintStyle: TextStyle(
              fontFamily: 'IBM',
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w500,
              color: AppColors.textMuted,
            ),
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            contentPadding: EdgeInsets.all(16.w),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14.r),
              borderSide: BorderSide(color: AppColors.border.withAlpha(140)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14.r),
              borderSide: BorderSide(color: AppColors.border.withAlpha(140)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14.r),
              borderSide: const BorderSide(
                color: AppColors.primary,
                width: 1.6,
              ),
            ),
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14.r),
              borderSide: BorderSide(color: AppColors.border.withAlpha(100)),
            ),
          ),
        ),
        if (!_isAnswered) ...[
          SizedBox(height: 12.h),
          SizedBox(
            height: 48.h,
            child: FilledButton.icon(
              onPressed: _isEvaluatingSentence ? null : _submitUserSentence,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14.r),
                ),
              ),
              icon: _isEvaluatingSentence
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.auto_awesome_rounded),
              label: Text(
                _isEvaluatingSentence
                    ? 'جاري تصحيح جملتك...'
                    : 'صحح جملتي بالذكاء الاصطناعي',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildOptionsList({required bool isEnglishOptions}) {
    const englishLabels = ['A', 'B', 'C', 'D', 'E', 'F'];
    const arabicLabels = ['أ', 'ب', 'ج', 'د', 'هـ', 'و'];

    return Column(
      children: List.generate(_question.options.length, (i) {
        final opt = _question.options[i];
        final isSelected = _selectedOptionIndex == i;
        final isCorrect = i == _question.correctIndex;
        final badgeLabel = isEnglishOptions
            ? (i < englishLabels.length ? englishLabels[i] : '${i + 1}')
            : (i < arabicLabels.length ? arabicLabels[i] : '${i + 1}');

        Color borderColor = AppColors.border.withAlpha(130);
        Color bgColor = Colors.white;
        Color textColor = AppColors.textPrimary;
        Color badgeBg = const Color(0xFFF1F5F9);
        Color badgeText = AppColors.textSecondary;

        if (_isAnswered) {
          if (isCorrect) {
            borderColor = const Color(0xFF10B981);
            bgColor = const Color(0xFFECFDF5);
            textColor = const Color(0xFF065F46);
            badgeBg = const Color(0xFF10B981);
            badgeText = Colors.white;
          } else if (isSelected) {
            borderColor = AppColors.error;
            bgColor = const Color(0xFFFEF2F2);
            textColor = const Color(0xFF991B1B);
            badgeBg = AppColors.error;
            badgeText = Colors.white;
          }
        } else if (isSelected) {
          borderColor = AppColors.primary;
          bgColor = AppColors.primary.withAlpha(18);
          badgeBg = AppColors.primary;
          badgeText = Colors.white;
        }

        return Padding(
          padding: EdgeInsets.only(bottom: 10.h),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(14.r),
            child: InkWell(
              onTap: _isAnswered ? null : () => _submitMcq(i),
              borderRadius: BorderRadius.circular(14.r),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 13.h),
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(14.r),
                  border: Border.all(color: borderColor, width: 1.4),
                  boxShadow: [
                    if (!_isAnswered)
                      BoxShadow(
                        color: Colors.black.withAlpha(5),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 28.w,
                      height: 28.w,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(8.r),
                      ),
                      child: Text(
                        badgeLabel,
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w800,
                          color: badgeText,
                        ),
                      ),
                    ),
                    SizedBox(width: 12.w),
                    Flexible(
                      child: Text(
                        opt,
                        textDirection: isEnglishOptions
                            ? TextDirection.ltr
                            : TextDirection.rtl,
                        textAlign: isEnglishOptions
                            ? TextAlign.left
                            : TextAlign.right,
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 14.5.sp,
                          fontWeight: FontWeight.w700,
                          color: textColor,
                        ),
                      ),
                    ),
                    if (_isAnswered && (isCorrect || isSelected))
                      SizedBox(width: 5.w),
                    if (_isAnswered && isCorrect)
                      const Icon(
                        Icons.check_circle_rounded,
                        color: Color(0xFF10B981),
                      )
                    else if (_isAnswered && isSelected && !isCorrect)
                      const Icon(Icons.cancel_rounded, color: AppColors.error),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildAnswerNotice() {
    final color = _isCurrentCorrect ? const Color(0xFF10B981) : AppColors.error;
    return Container(
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: _isCurrentCorrect
            ? const Color(0xFFECFDF5)
            : const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(color: color.withAlpha(150)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(20),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _isCurrentCorrect
                ? Icons.verified_rounded
                : Icons.info_outline_rounded,
            color: color,
          ),
          SizedBox(width: 5.w),
          Flexible(
            child: Text(
              _isCurrentCorrect ? 'إجابة ممتازة!' : 'انتبه للمعلومة الصحيحة',
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 14.5.sp,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeedbackCard() {
    final bg = _isCurrentCorrect
        ? const Color(0xFFECFDF5)
        : const Color(0xFFFEF2F2);
    final border = _isCurrentCorrect
        ? const Color(0xFF10B981)
        : AppColors.error;

    return Container(
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(color: border.withAlpha(150)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_sentenceResult != null) ...[
            Text(
              _sentenceResult!.feedbackArabic,
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 13.sp,
                color: AppColors.textPrimary,
                height: 1.5,
              ),
            ),
            if (_sentenceResult!.correctedSentence.isNotEmpty) ...[
              SizedBox(height: 8.h),
              Container(
                padding: EdgeInsets.all(10.w),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10.r),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الصياغة الأفضل:',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      _sentenceResult!.correctedSentence,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_sentenceResult!.grammarTipArabic.isNotEmpty) ...[
              SizedBox(height: 6.h),
              Text(
                '💡 ${_sentenceResult!.grammarTipArabic}',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 12.sp,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ] else
            Text(
              _question.explanation,
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 13.sp,
                color: AppColors.textPrimary,
                height: 1.5,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCompletionView() {
    final total = widget.exam.questions.length;
    final pct = total > 0 ? ((_correctCount / total) * 100).round() : 0;

    return Padding(
      padding: EdgeInsets.all(24.w),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 96.w,
            height: 96.w,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [AppColors.primary, Color(0xFF0EA5E9)],
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withAlpha(65),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Center(
              child: Text(
                '$pct%',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 27.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          SizedBox(height: 20.h),
          Text(
            pct >= 80
                ? 'أداء أسطوري!'
                : pct >= 50
                ? 'عمل رائع ومستمر!'
                : 'بداية جيدة، استمر في التدريب!',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 21.sp,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          SizedBox(height: 10.h),
          Text(
            'أجبت بشكل صحيح على $_correctCount من $total سؤال ($pct%)',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 14.sp,
              color: AppColors.textSecondary,
            ),
          ),
          SizedBox(height: 20.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18.r),
              border: Border.all(color: AppColors.border.withAlpha(110)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _StatPill(
                  label: 'الإجابات',
                  value: '$_correctCount / $total',
                  color: AppColors.primary,
                ),
                Container(width: 1, height: 30.h, color: AppColors.border),
                _StatPill(
                  label: 'النسبة',
                  value: '$pct%',
                  color: const Color(0xFF10B981),
                ),
                Container(width: 1, height: 30.h, color: AppColors.border),
                _StatPill(
                  label: 'أطول سلسلة',
                  value: '$_bestStreak 🔥',
                  color: const Color(0xFFD97706),
                ),
              ],
            ),
          ),
          if (_earnedPoints > 0) ...[
            SizedBox(height: 14.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(14.r),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withAlpha(140),
                ),
              ),
              child: Text(
                '+$_earnedPoints نقطة جديدة في رصيدك!',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFFB45309),
                ),
              ),
            ),
          ],
          SizedBox(height: 28.h),
          SizedBox(
            width: double.infinity,
            height: 50.h,
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16.r),
                ),
              ),
              child: Text(
                'العودة إلى إمتحناتي',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpeedPill extends StatelessWidget {
  const _SpeedPill({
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
      color: selected ? AppColors.primary : Colors.transparent,
      borderRadius: BorderRadius.circular(10.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10.r),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            fontFamily: 'IBM',
            fontSize: 16.sp,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        SizedBox(height: 2.h),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'IBM',
            fontSize: 11.sp,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
