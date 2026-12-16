import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../core/services/feature_quota_service.dart';
import '../../../../core/widgets/subscription_limit_hint.dart';
import '../../../core/theme/app_colors.dart';
import '../../../novels/data/novels_repository.dart';
import '../../../novels/domain/novel_entities.dart';
import '../../../novels/presentation/widgets/novel_chapter_quiz_screen.dart';
import '../../../novels/presentation/widgets/novel_subscription_sheet.dart';
import '../../data/ai_assistant_service.dart';
import '../../data/study_ai_conversation_cache.dart';

enum _ChatAiMode {
  summary(
    'تلخيص',
    Icons.summarize_outlined,
    'لخّص هذه الصفحات الدراسية بشكل واضح ومرتب.',
  ),
  keyPoints(
    'أهم النقاط',
    Icons.format_list_bulleted_rounded,
    'استخرج أهم النقاط الأساسية من هذه الصفحات في نقاط مرتبة.',
  ),
  exam('امتحان', Icons.quiz_outlined, '');

  const _ChatAiMode(this.label, this.icon, this.prompt);
  final String label;
  final IconData icon;
  final String prompt;
}

class _ChatMessage {
  const _ChatMessage({
    required this.isUser,
    required this.text,
    this.badgeTitle,
    this.isUnrelated = false,
    this.isError = false,
    this.retryAction,
    this.isInitialContext = false,
    this.showInteractiveExamHint = false,
  });

  final bool isUser;
  final String text;
  final String? badgeTitle;
  final bool isUnrelated;
  final bool isError;
  final Future<void> Function()? retryAction;
  final bool isInitialContext;
  final bool showInteractiveExamHint;
}

class PdfAssistantChatScreen extends StatefulWidget {
  const PdfAssistantChatScreen({
    super.key,
    this.initialAnswer,
    this.studyContext,
    this.pageText = '',
    this.pagesTexts,
    this.pdfPath,
    this.imagePaths,
    this.totalPages,
    this.onExtractPageText,
    this.onSaveSummary,
    this.onSaveExam,
    this.onExamCompleted,
    this.savedExamQuestions,
    this.cacheKey,
    this.documentTitle = 'صفحات الدراسة',
    this.initialFontSize = 14.5,
  });

  final String? initialAnswer;
  final String? studyContext;
  final String pageText;
  final Map<int, String>? pagesTexts;
  final String? pdfPath;
  final List<String>? imagePaths;
  final int? totalPages;
  final Future<String> Function(int pageIndex)? onExtractPageText;
  final Future<void> Function(List<int> pageIndices, String summary)?
  onSaveSummary;
  final Future<void> Function(
    List<int> pageIndices,
    List<NovelChapterQuestion> questions,
  )?
  onSaveExam;
  final Future<void> Function(String examId, int correctCount, int totalCount)?
  onExamCompleted;
  final List<NovelChapterQuestion>? savedExamQuestions;
  final String? cacheKey;
  final String documentTitle;
  final double initialFontSize;

  static bool isUnrelatedResponse(String text) {
    final normalized = text.trim();
    if (normalized.length > 260) return false;
    const markers = [
      'غير مرتبط بمحتوى',
      'ليس له علاقة بالمحتوى',
      'لا يتعلق بمحتوى',
      'خارج نطاق النص',
      'خارج نطاق الصفحات',
      'غير مرتبطة بمحتوى',
      'خارج إطار التعلم',
    ];
    return markers.any(normalized.contains);
  }

  static TextDirection detectTextDirection(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return TextDirection.rtl;
    final arabicMatches = RegExp(r'[\u0600-\u06FF]').allMatches(trimmed).length;
    final latinMatches = RegExp(r'[a-zA-Z]').allMatches(trimmed).length;
    if (arabicMatches == 0 && latinMatches > 0) {
      return TextDirection.ltr;
    }
    return arabicMatches >= latinMatches
        ? TextDirection.rtl
        : TextDirection.ltr;
  }

  @override
  State<PdfAssistantChatScreen> createState() => _PdfAssistantChatScreenState();
}

class _PdfAssistantChatScreenState extends State<PdfAssistantChatScreen> {
  static const int _maxSelectedPages = 3;
  static const int _pageBatchSize = 4;
  static const int _chatPageSize = 15;

  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final _dropdownScrollController = ScrollController();
  final List<_ChatMessage> _messages = [];

  AiAssistantService? _session;
  FeatureQuotaSnapshot? _quota;
  List<NovelChapterQuestion>? _generatedExam;
  bool _loading = false;
  int _requestGeneration = 0;
  int _visibleMessagesCount = _chatPageSize;
  String _currentChatId = DateTime.now().millisecondsSinceEpoch.toString();
  String? _validationError;
  late double _fontSize;
  bool _showFontSlider = false;
  bool _isPagesDropdownOpen = false;
  bool _isPagesExpanded = false;
  bool _showRecentConversations = false;
  int _visiblePagesCount = _pageBatchSize;
  late final Map<int, String> _mutablePagesTexts;
  late final int _totalPageCount;
  final Set<int> _selectedPages = <int>{};
  final Set<int> _savedMessageIndices = <int>{};
  final Map<int, Uint8List> _pageThumbnails = <int, Uint8List>{};
  final Set<int> _loadingThumbnails = <int>{};
  PdfDocument? _pdfDocument;
  bool _openingPdfDoc = false;
  List<Map<String, dynamic>> _recentConversations = [];
  File? _historyFile;

  bool get _isFollowUpOnly =>
      widget.initialAnswer != null && widget.initialAnswer!.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _fontSize = widget.initialFontSize.clamp(12.0, 26.0);

    _mutablePagesTexts = Map<int, String>.from(widget.pagesTexts ?? const {});
    final imgCount = widget.imagePaths?.length ?? 0;
    final mapMax = _mutablePagesTexts.isEmpty
        ? 0
        : (_mutablePagesTexts.keys.reduce((a, b) => a > b ? a : b) + 1);
    _totalPageCount = [
      widget.totalPages ?? 0,
      imgCount,
      mapMax,
      1,
    ].reduce((a, b) => a > b ? a : b);

    if (_mutablePagesTexts.isNotEmpty) {
      final sorted = _mutablePagesTexts.keys.toList()..sort();
      for (final p in sorted.take(_maxSelectedPages)) {
        _selectedPages.add(p);
      }
    } else {
      _selectedPages.add(0);
    }

    if (widget.savedExamQuestions != null &&
        widget.savedExamQuestions!.isNotEmpty) {
      _generatedExam = widget.savedExamQuestions;
    }

    if (_isFollowUpOnly) {
      _messages.add(
        _ChatMessage(
          isUser: false,
          text: widget.initialAnswer!,
          badgeTitle: 'الإجابة المرجعية',
          isInitialContext: true,
        ),
      );
    }

    _dropdownScrollController.addListener(_onDropdownScroll);
    _scrollController.addListener(_onChatScroll);
    _loadQuota();
    _loadRecentConversations();
  }

  void _onChatScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels <= 40 &&
        _visibleMessagesCount < _messages.length) {
      setState(() {
        _visibleMessagesCount = (_visibleMessagesCount + _chatPageSize).clamp(
          0,
          _messages.length,
        );
      });
    }
  }

  void _cancelActiveRequest() {
    if (!_loading) return;
    _requestGeneration++;
    final activeSession = _session;
    _session = null;
    if (activeSession != null) {
      unawaited(activeSession.close());
    }
    setState(() {
      _loading = false;
      _messages.add(
        const _ChatMessage(
          isUser: false,
          text: 'تم إيقاف الإرسال.',
          badgeTitle: 'تم الإلغاء',
        ),
      );
    });
    _scrollToBottom();
  }

  @override
  void dispose() {
    if (_session != null) unawaited(_session!.close());
    _pdfDocument?.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    _dropdownScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadPageThumbnail(int pageIndex) async {
    final path = widget.pdfPath;
    if (path == null || path.isEmpty) return;
    if (_pageThumbnails.containsKey(pageIndex) ||
        _loadingThumbnails.contains(pageIndex)) {
      return;
    }
    _loadingThumbnails.add(pageIndex);
    try {
      if (_pdfDocument == null && !_openingPdfDoc) {
        _openingPdfDoc = true;
        try {
          _pdfDocument = await PdfDocument.openFile(path);
        } finally {
          _openingPdfDoc = false;
        }
      }
      final doc = _pdfDocument;
      if (doc == null || pageIndex < 0 || pageIndex >= doc.pages.length) {
        return;
      }
      final page = doc.pages[pageIndex];
      final targetWidth = 180.0;
      final ratio = page.width > 0 ? (page.height / page.width) : 1.4;
      final targetHeight = (targetWidth * ratio).clamp(160.0, 320.0);

      final pdfImage = await page.render(
        fullWidth: targetWidth,
        fullHeight: targetHeight,
      );
      if (pdfImage == null) return;
      final uiImage = await pdfImage.createImage();
      pdfImage.dispose();
      final byteData = await uiImage.toByteData(format: ui.ImageByteFormat.png);
      uiImage.dispose();
      if (byteData != null && mounted) {
        setState(() {
          _pageThumbnails[pageIndex] = byteData.buffer.asUint8List();
        });
      }
    } catch (_) {
    } finally {
      _loadingThumbnails.remove(pageIndex);
    }
  }

  String get _docHistoryKey {
    final raw = (widget.cacheKey ?? widget.documentTitle).trim();
    return md5.convert(utf8.encode(raw)).toString();
  }

  Future<void> _loadQuota() async {
    final s = await FeatureQuotaService.instance.getStatus(
      LimitedFeature.pdfAi,
    );
    if (mounted) setState(() => _quota = s);
  }

  Future<void> _loadRecentConversations() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _historyFile = File('${dir.path}/ai_assistant_history_v1.json');
      if (!await _historyFile!.exists()) return;
      final raw = await _historyFile!.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final list = decoded[_docHistoryKey];
      if (list is List && mounted) {
        setState(() {
          _recentConversations = list
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _saveConversationToCache({
    required String title,
    required String answer,
    required List<int> pages,
    String? question,
  }) async {
    try {
      if (_historyFile == null) {
        final dir = await getApplicationSupportDirectory();
        _historyFile = File('${dir.path}/ai_assistant_history_v1.json');
      }
      final cleanAnswer = answer.trim();
      if (cleanAnswer.isEmpty) return;

      final serializedMessages = _messages
          .where((m) => !m.isError && m.badgeTitle != 'تم الإلغاء')
          .map(
            (m) => <String, dynamic>{
              'isUser': m.isUser,
              'text': m.text,
              if (m.badgeTitle != null) 'badgeTitle': m.badgeTitle,
              if (m.showInteractiveExamHint) 'showInteractiveExamHint': true,
            },
          )
          .toList();

      final entry = <String, dynamic>{
        'id': _currentChatId,
        'title': title,
        if (question != null && question.trim().isNotEmpty)
          'question': question.trim(),
        'answer': cleanAnswer,
        'pages': pages.map((p) => p + 1).toList(),
        'messages': serializedMessages,
        'createdAt': DateTime.now().toIso8601String(),
      };

      final updated = <Map<String, dynamic>>[
        entry,
        ..._recentConversations.where(
          (e) =>
              (e['id'] != null && e['id'] != _currentChatId) ||
              (e['id'] == null &&
                  (e['title'] != title || e['answer'] != cleanAnswer)),
        ),
      ].take(20).toList();

      if (mounted) {
        setState(() => _recentConversations = updated);
      }

      Map<String, dynamic> all = {};
      if (await _historyFile!.exists()) {
        final raw = await _historyFile!.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            all = Map<String, dynamic>.from(decoded);
          }
        }
      }
      all[_docHistoryKey] = updated;
      await _historyFile!.writeAsString(jsonEncode(all), flush: true);
    } catch (_) {}
  }

  String? _findCachedAnswer({
    required String title,
    required List<int> orderedPages1Based,
  }) {
    for (final item in _recentConversations) {
      if (item['title']?.toString() != title) continue;
      final cachedPages =
          (item['pages'] as List?)
              ?.map((e) => int.tryParse(e.toString()) ?? -1)
              .where((e) => e > 0)
              .toList()
            ?..sort();
      if (cachedPages == null ||
          cachedPages.length != orderedPages1Based.length) {
        continue;
      }
      var same = true;
      for (var i = 0; i < cachedPages.length; i++) {
        if (cachedPages[i] != orderedPages1Based[i]) {
          same = false;
          break;
        }
      }
      if (same) {
        final ans = item['answer']?.toString().trim() ?? '';
        if (ans.isNotEmpty) return ans;
      }
    }
    return null;
  }

  void _openCachedConversation(Map<String, dynamic> item) {
    final title = item['title']?.toString() ?? 'محادثة محفوظة';
    final answer = item['answer']?.toString() ?? '';
    final question = item['question']?.toString() ?? '';
    final savedMessages = item['messages'];

    final restored = <_ChatMessage>[];
    if (savedMessages is List && savedMessages.isNotEmpty) {
      for (final raw in savedMessages) {
        if (raw is! Map) continue;
        final text = raw['text']?.toString() ?? '';
        if (text.trim().isEmpty) continue;
        restored.add(
          _ChatMessage(
            isUser: raw['isUser'] == true,
            text: text,
            badgeTitle: raw['badgeTitle']?.toString(),
            showInteractiveExamHint: raw['showInteractiveExamHint'] == true,
          ),
        );
      }
    }

    if (restored.isEmpty) {
      if (answer.isEmpty) return;
      if (question.trim().isNotEmpty) {
        restored.add(_ChatMessage(isUser: true, text: question.trim()));
      }
      restored.add(
        _ChatMessage(isUser: false, text: answer, badgeTitle: title),
      );
    }

    setState(() {
      _showRecentConversations = false;
      _currentChatId =
          item['id']?.toString() ??
          DateTime.now().millisecondsSinceEpoch.toString();
      _messages
        ..clear()
        ..addAll(restored);
      _visibleMessagesCount = restored.length.clamp(
        _chatPageSize,
        restored.length,
      );
    });
    _scrollToBottom();
  }

  void _onDropdownScroll() {
    if (!_dropdownScrollController.hasClients) return;
    final pos = _dropdownScrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 24 &&
        _visiblePagesCount < _totalPageCount) {
      setState(() {
        _visiblePagesCount = (_visiblePagesCount + _pageBatchSize).clamp(
          0,
          _totalPageCount,
        );
      });
    }
  }

  void _scrollToBottom() {
    void doScroll() {
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      _scrollController.animateTo(
        maxExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      doScroll();
      Future<void>.delayed(const Duration(milliseconds: 90), doScroll);
    });
  }

  void _togglePage(int pageIndex) {
    setState(() {
      if (_selectedPages.contains(pageIndex)) {
        if (_selectedPages.length > 1) {
          _selectedPages.remove(pageIndex);
        }
      } else {
        if (_selectedPages.length >= _maxSelectedPages) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('الحد الأقصى 3 صفحات في المرة الواحدة.'),
            ),
          );
          return;
        }
        _selectedPages.add(pageIndex);
      }
    });
  }

  void _selectUpToMaxAll() {
    setState(() {
      _selectedPages
        ..clear()
        ..addAll(
          List.generate(_totalPageCount.clamp(0, _maxSelectedPages), (i) => i),
        );
    });
  }

  Future<String> _ensureAndBuildCombinedSelectedText() async {
    if (_isFollowUpOnly &&
        (widget.studyContext?.trim().isNotEmpty ?? false) &&
        _mutablePagesTexts.isEmpty) {
      return widget.studyContext!;
    }
    final ordered = _selectedPages.toList()..sort();
    for (final idx in ordered) {
      final existing = _mutablePagesTexts[idx]?.trim() ?? '';
      if (existing.isEmpty && widget.onExtractPageText != null) {
        final extracted = await widget.onExtractPageText!(idx);
        if (extracted.trim().isNotEmpty) {
          _mutablePagesTexts[idx] = extracted.trim();
        }
      }
    }
    if (_mutablePagesTexts.isEmpty) {
      return widget.studyContext?.trim().isNotEmpty == true
          ? widget.studyContext!
          : widget.pageText;
    }
    return ordered
        .where((idx) => (_mutablePagesTexts[idx]?.trim().isNotEmpty ?? false))
        .map((idx) => '--- صفحة ${idx + 1} ---\n${_mutablePagesTexts[idx]}')
        .join('\n\n')
        .trim();
  }

  Future<String> _buildContinuousChatContext(
    String currentQuestion,
    String pagesContent,
  ) async {
    final inMemoryTurns = <StudyAiTurn>[];
    final history = _messages
        .where((m) => !m.isInitialContext && !m.isError)
        .toList();
    // Pair consecutive user -> assistant messages (excluding the trailing
    // user message that was just appended for the current request).
    final limit = history.isNotEmpty && history.last.isUser
        ? history.length - 1
        : history.length;
    final orderedPages1Based = (_selectedPages.toList()..sort())
        .map((p) => p + 1)
        .toList();
    for (var i = 0; i + 1 < limit; i++) {
      final curr = history[i];
      final next = history[i + 1];
      if (curr.isUser && !next.isUser) {
        inMemoryTurns.add(
          StudyAiTurn(
            question: curr.text,
            answer: next.text,
            pages: orderedPages1Based,
            timestampIso: '',
          ),
        );
        i++;
      }
    }

    return StudyAiConversationCache.instance.buildContinuousContext(
      docKey: _docHistoryKey,
      currentQuestion: currentQuestion,
      pagesContent: pagesContent,
      inMemoryTurns: inMemoryTurns,
      initialReferenceAnswer: _isFollowUpOnly ? widget.initialAnswer : null,
    );
  }

  String _examIdFor(List<NovelChapterQuestion> questions) {
    final raw = questions.map((q) => q.question).join('|');
    return 'study_exam_${md5.convert(utf8.encode(raw)).toString()}';
  }

  static bool _isExamRequestText(String text) {
    final lower = text.toLowerCase();
    const keywords = [
      'امتحان',
      'اختبار',
      'اسئله',
      'أسئلة',
      'اسئلة',
      'كويز',
      'exam',
      'quiz',
      'test',
    ];
    return keywords.any(lower.contains);
  }

  static String _buildExamPrompt(int count) {
    final safeCount = count.clamp(1, 100);
    return 'Do NOT use any interactive quiz or Canvas. Return ONLY a JSON Array of $safeCount multiple-choice questions where the questions, options, and explanations are ALL in English, with NO intro or extra text, in this exact format:\n'
        '[{"question":"Question in English?","options":["Option A","Option B","Option C","Option D"],"correctIndex":0,"explanation":"Short explanation in English"}]';
  }

  Future<void> _openQuiz(List<NovelChapterQuestion> questions) async {
    if (questions.isEmpty) return;
    final examId = _examIdFor(questions);
    final chapter = NovelChapter(
      id: examId,
      title: 'امتحان ${widget.documentTitle}',
      order: 1,
      text: _mutablePagesTexts.values.join('\n\n'),
      translation: '',
      audioUrl: '',
      questions: questions,
    );

    await NovelChapterQuizScreen.open(
      context,
      novelTitle: widget.documentTitle,
      chapter: chapter,
      onCompleted: (result) async {
        if (widget.onExamCompleted != null) {
          await widget.onExamCompleted!(
            examId,
            result.correctCount,
            result.totalCount,
          );
        }
        final alreadyDone = await FeatureQuotaService.instance
            .hasCompletedStudyExam(examId);
        if (alreadyDone) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'أنهيت المراجعة (${result.correctCount}/${result.totalCount}) — النقاط تُحسب في المحاولة الأولى فقط.',
                ),
              ),
            );
          }
          return;
        }

        await FeatureQuotaService.instance.markStudyExamCompleted(examId);
        if (result.correctCount > 0) {
          try {
            await NovelsRepository().awardNovelProgressPoints(
              eventType: 'study_exam',
              reference: examId,
              answers: result.answers,
            );
          } catch (_) {}
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'أحسنت! حصلت على ${result.correctCount} نقاط من أصل ${result.totalCount} في المحاولة الأولى.',
              ),
            ),
          );
        }
      },
    );
  }

  Future<void> _onExamModeTapped() async {
    final hasSub = _quota?.hasSubscription == true;
    var selectedCount = 5;
    final customController = TextEditingController(text: '5');
    String? inputError;

    final chosenCount = await showDialog<int>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> requireSubscription() async {
              final ok = await NovelSubscriptionSheet.show(
                context,
                message:
                    'تحديد عدد أسئلة الامتحان (حتى 100 سؤال) متاح للمشتركين فقط. اشترك الآن للوصول الكامل.',
              );
              if (ok == true && mounted) {
                await _loadQuota();
                if (context.mounted) {
                  setDialogState(() {});
                }
              }
            }

            final subscribed = _quota?.hasSubscription == true || hasSub;
            const presets = [5, 10, 20, 30, 50, 100];

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              title: const Row(
                children: [
                  Icon(Icons.quiz_outlined, color: AppColors.primary),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'إعداد عدد أسئلة الامتحان',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      subscribed
                          ? 'اختر عدد الأسئلة المطلوب (بحد أقصى 100 سؤال):'
                          : 'العدد الافتراضي 5 أسئلة. اشترك لتحديد عدد مخصص حتى 100 سؤال:',
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 12.5,
                        color: Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: presets.map((count) {
                        final isLocked = !subscribed && count != 5;
                        final isSelected = selectedCount == count;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            if (isLocked) {
                              requireSubscription();
                              return;
                            }
                            setDialogState(() {
                              selectedCount = count;
                              customController.text = '$count';
                              inputError = null;
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppColors.primary.withValues(alpha: 0.12)
                                  : isLocked
                                  ? const Color(0xFFF1F5F9)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? AppColors.primary
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isLocked) ...[
                                  const Icon(
                                    Icons.lock_outline_rounded,
                                    size: 14,
                                    color: Color(0xFF94A3B8),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  '$count سؤال',
                                  style: TextStyle(
                                    fontFamily: 'IBM',
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: isLocked
                                        ? const Color(0xFF94A3B8)
                                        : isSelected
                                        ? AppColors.primary
                                        : const Color(0xFF1E293B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: customController,
                      readOnly: !subscribed,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onTap: !subscribed ? requireSubscription : null,
                      onChanged: (val) {
                        final parsed = int.tryParse(val.trim());
                        setDialogState(() {
                          if (parsed == null || parsed < 1 || parsed > 100) {
                            inputError = 'أدخل رقماً من 1 إلى 100';
                          } else {
                            selectedCount = parsed;
                            inputError = null;
                          }
                        });
                      },
                      decoration: InputDecoration(
                        labelText: 'عدد مخصص (1 - 100)',
                        errorText: inputError,
                        suffixIcon: !subscribed
                            ? const Icon(
                                Icons.lock_outline_rounded,
                                size: 18,
                                color: Color(0xFF94A3B8),
                              )
                            : null,
                        labelStyle: const TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12.5,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text(
                    'إلغاء',
                    style: TextStyle(fontFamily: 'IBM'),
                  ),
                ),
                FilledButton(
                  onPressed: inputError != null
                      ? null
                      : () {
                          final count = subscribed
                              ? (int.tryParse(customController.text.trim()) ??
                                        selectedCount)
                                    .clamp(1, 100)
                              : 5;
                          Navigator.of(dialogContext).pop(count);
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'إنشاء الامتحان',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );

    customController.dispose();
    if (chosenCount == null || !mounted) return;

    await _runModeOrQuestion(
      _buildExamPrompt(chosenCount),
      badgeTitle: 'امتحان ($chosenCount سؤال)',
      userBubbleText: 'أنشئ امتحاناً من $chosenCount سؤال على الصفحات المحددة',
      isExam: true,
      examQuestionCount: chosenCount,
    );
  }

  Future<void> _runModeOrQuestion(
    String rawQuestion, {
    String? badgeTitle,
    String? userBubbleText,
    bool isCustomQuestion = false,
    bool isQuickAction = false,
    bool isExam = false,
    int examQuestionCount = 5,
    bool checkCache = false,
  }) async {
    if (_loading) return;
    final question = rawQuestion.trim();

    if (isCustomQuestion) {
      final err = AiAssistantService.validateStudyQuestion(question);
      if (err != null) {
        setState(() => _validationError = err);
        return;
      }
    }

    if (checkCache && badgeTitle != null && !isExam) {
      final orderedPages1Based = (_selectedPages.toList()..sort())
          .map((p) => p + 1)
          .toList();
      final cached = _findCachedAnswer(
        title: badgeTitle,
        orderedPages1Based: orderedPages1Based,
      );
      if (cached != null) {
        setState(() {
          _validationError = null;
          _isPagesDropdownOpen = false;
          _messages.add(
            _ChatMessage(
              isUser: false,
              text: cached,
              badgeTitle: '$badgeTitle (من المحفوظ)',
            ),
          );
        });
        _scrollToBottom();
        return;
      }
    }

    setState(() {
      _validationError = null;
      _loading = true;
      _isPagesDropdownOpen = false;
      _messages.add(
        _ChatMessage(isUser: true, text: userBubbleText ?? question),
      );
      if (isCustomQuestion) {
        _inputController.clear();
      }
    });
    _scrollToBottom();

    final gen = ++_requestGeneration;

    final pagesText = await _ensureAndBuildCombinedSelectedText();
    if (!mounted || gen != _requestGeneration) return;

    if (pagesText.trim().isEmpty) {
      setState(() {
        _loading = false;
        _messages.add(
          _ChatMessage(
            isUser: false,
            text: 'لا يوجد نص واضح في الصفحات المحددة.',
            isError: true,
            retryAction: () => _runModeOrQuestion(
              rawQuestion,
              badgeTitle: badgeTitle,
              userBubbleText: userBubbleText,
              isCustomQuestion: false,
              isQuickAction: true,
              isExam: isExam,
              examQuestionCount: examQuestionCount,
            ),
          ),
        );
      });
      _scrollToBottom();
      return;
    }

    final quota = await FeatureQuotaService.instance.consume(
      LimitedFeature.pdfAi,
    );
    if (!mounted || gen != _requestGeneration) return;
    setState(() => _quota = quota);

    if (!quota.allowed) {
      setState(() => _loading = false);
      final ok = await NovelSubscriptionSheet.show(
        context,
        message: 'انتهت حصة الذكاء الاصطناعي اليومية. اختر باقة لزيادة الحد.',
      );
      if (ok == true && mounted) {
        await _loadQuota();
      }
      return;
    }

    final isTextExamRequest =
        !isExam &&
        (isCustomQuestion || isQuickAction) &&
        _isExamRequestText(question);
    final contextToUse = isExam
        ? pagesText
        : await _buildContinuousChatContext(
            userBubbleText ?? question,
            pagesText,
          );
    if (!mounted || gen != _requestGeneration) return;
    final promptToSend = isExam
        ? question
        : isTextExamRequest
        ? 'اكتب للطالب امتحاناً نصياً عادياً ومرتباً بالأسئلة فقط في نص عادي واضح بدون أي اختبار تفاعلي أو Canvas أو أكواد، وباللهجة المصرية البسيطة أو لغة المادة الدراسية المرفقة. '
              'إذا كان الطلب خارج إطار الدراسة المرفقة، أجب فقط بـ: '
              '"عذرًا، هذا السؤال غير مرتبط بمحتوى الصفحات الدراسية المرفقة."\n'
              'الطلب: $question'
        : (isCustomQuestion || isQuickAction)
        ? 'أجب باللهجة المصرية البسيطة والواضحة في إطار التعلم والدراسة فقط بناءً على الصفحات الدراسية وسجل المحادثة المرفق. '
              'إذا كان سؤال الطالب خارج إطار التعلم أو لا يتعلق بالدراسة، أجب فقط بـ: '
              '"عذرًا، هذا السؤال غير مرتبط بمحتوى الصفحات الدراسية المرفقة."\n'
              'الطلب: $question'
        : question;

    setState(() => _session = AiAssistantService());
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || gen != _requestGeneration) return;
      final isLargeExam = isExam && examQuestionCount > 15;
      final rawReply = await _session!
          .ask(
            promptToSend,
            contextToUse,
            allowEnglish: isExam,
            startNewChat: true,
            responseTimeout: Duration(seconds: isLargeExam ? 120 : 45),
          )
          .timeout(Duration(seconds: isLargeExam ? 160 : 95));

      if (!mounted || gen != _requestGeneration) return;

      if (isExam) {
        final orderedPages = _selectedPages.toList()..sort();
        final examId = 'study_${DateTime.now().millisecondsSinceEpoch}';
        final parsed = AiAssistantService.parseQuizQuestions(
          rawReply,
          chapterId: examId,
        );
        if (widget.onSaveExam != null) {
          await widget.onSaveExam!(orderedPages, parsed);
        }
        if (mounted && gen == _requestGeneration) {
          setState(() {
            _generatedExam = parsed;
            _messages.add(
              _ChatMessage(
                isUser: false,
                text:
                    'تم إنشاء امتحان مكون من ${parsed.length} أسئلة وحفظه بنجاح. يمكنك البدء من الزر بالأعلى.',
                badgeTitle: badgeTitle ?? 'الامتحان',
              ),
            );
          });
        }
        return;
      }

      final reply = AiAssistantService.sanitizeModelOutput(rawReply);
      final unrelated = PdfAssistantChatScreen.isUnrelatedResponse(reply);
      setState(() {
        _messages.add(
          _ChatMessage(
            isUser: false,
            text: reply,
            badgeTitle: badgeTitle ?? 'المساعد الذكي',
            isUnrelated: unrelated,
            showInteractiveExamHint: isTextExamRequest && !unrelated,
            retryAction: unrelated
                ? () => _runModeOrQuestion(
                    rawQuestion,
                    badgeTitle: badgeTitle,
                    userBubbleText: userBubbleText,
                    isQuickAction: true,
                  )
                : null,
          ),
        );
      });

      if (!unrelated) {
        final orderedPages = _selectedPages.toList()..sort();
        final chatTitle =
            badgeTitle ??
            (isCustomQuestion
                ? (question.length > 32
                      ? '${question.substring(0, 32)}...'
                      : question)
                : 'إجابة المساعد');
        unawaited(
          StudyAiConversationCache.instance.recordTurn(
            docKey: _docHistoryKey,
            question: userBubbleText ?? question,
            answer: reply,
            pages1Based: orderedPages.map((p) => p + 1).toList(),
          ),
        );
        unawaited(
          _saveConversationToCache(
            title: chatTitle,
            answer: reply,
            pages: orderedPages,
            question: userBubbleText ?? question,
          ),
        );
      }
    } catch (e, st) {
      debugPrint('[PdfAssistantChatScreen] AI request failed: $e\n$st');
      if (!mounted || gen != _requestGeneration) return;
      setState(() {
        _messages.add(
          _ChatMessage(
            isUser: false,
            text: 'حدثت مشكلة، حاول مرة ثانية.',
            isError: true,
            retryAction: () => _runModeOrQuestion(
              rawQuestion,
              badgeTitle: badgeTitle,
              userBubbleText: userBubbleText,
              isQuickAction: true,
              isExam: isExam,
              examQuestionCount: examQuestionCount,
            ),
          ),
        );
      });
    } finally {
      if (_session != null) unawaited(_session!.close());
      if (mounted && gen == _requestGeneration) {
        setState(() {
          _loading = false;
          _session = null;
        });
        _scrollToBottom();
      }
    }
  }

  void _summarizeMore(String targetText) {
    _runModeOrQuestion(
      'لخّص هذه الإجابة بشكل أكثر إيجازاً ووضوحاً في نقاط مرتبة ومختصرة:\n\n$targetText',
      badgeTitle: 'ملخص أكثر إيجازاً',
      userBubbleText: 'لخّص هذه الإجابة أكثر',
      isQuickAction: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleCount = _visiblePagesCount.clamp(0, _totalPageCount);
    final isLimitReached = _selectedPages.length >= _maxSelectedPages;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          titleSpacing: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            color: const Color(0xFF0F172A),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.primary, AppColors.primaryDark],
                  ),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'مساعد الدراسة الذكي',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      widget.documentTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _showFontSlider = !_showFontSlider),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: _showFontSlider
                        ? AppColors.primary.withValues(alpha: 0.12)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _showFontSlider
                          ? AppColors.primary
                          : AppColors.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.format_size_rounded,
                        size: 16,
                        color: _showFontSlider
                            ? AppColors.primary
                            : const Color(0xFF334155),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'الخط ${_fontSize.toInt()}',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _showFontSlider
                              ? AppColors.primary
                              : const Color(0xFF334155),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1, color: AppColors.border),
          ),
        ),
        body: Column(
          children: [
            if (_session != null)
              SizedBox(
                width: 1,
                height: 1,
                child: Opacity(
                  opacity: 0,
                  child: WebViewWidget(controller: _session!.controller),
                ),
              ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: _showFontSlider
                  ? _buildFontSliderBar()
                  : const SizedBox.shrink(),
            ),
            _buildTopControlsSection(),
            Expanded(
              child: _messages.isEmpty
                  ? _buildEmptyState()
                  : Builder(
                      builder: (context) {
                        final startIndex =
                            (_messages.length - _visibleMessagesCount).clamp(
                              0,
                              _messages.length,
                            );
                        final hasMore = startIndex > 0;
                        final visibleLength = _messages.length - startIndex;
                        final totalItems =
                            (hasMore ? 1 : 0) +
                            visibleLength +
                            (_loading ? 1 : 0);

                        return ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                          itemCount: totalItems,
                          itemBuilder: (context, index) {
                            if (hasMore && index == 0) {
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Center(
                                  child: TextButton.icon(
                                    onPressed: () => setState(() {
                                      _visibleMessagesCount =
                                          (_visibleMessagesCount +
                                                  _chatPageSize)
                                              .clamp(0, _messages.length);
                                    }),
                                    icon: const Icon(
                                      Icons.expand_less_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      'عرض رسائل أقدم ($startIndex)',
                                      style: const TextStyle(
                                        fontFamily: 'IBM',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }
                            final offset = hasMore ? index - 1 : index;
                            if (offset == visibleLength) {
                              return _buildLoadingBubble();
                            }
                            final realIndex = startIndex + offset;
                            final msg = _messages[realIndex];
                            if (msg.isUser) {
                              return _buildUserBubble(msg);
                            }
                            return _buildAssistantBubble(msg, realIndex);
                          },
                        );
                      },
                    ),
            ),
            _buildInputSection(visibleCount, isLimitReached),
          ],
        ),
      ),
    );
  }

  Widget _buildFontSliderBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          const Text(
            'حجم الخط',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF334155),
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            'أ',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
                activeTrackColor: AppColors.primary,
                inactiveTrackColor: const Color(0xFFE2E8F0),
                thumbColor: AppColors.primary,
              ),
              child: Slider(
                value: _fontSize,
                min: 12,
                max: 26,
                divisions: 7,
                label: '${_fontSize.toInt()}',
                onChanged: (v) => setState(() => _fontSize = v),
              ),
            ),
          ),
          const Text(
            'أ',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.primaryDark,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${_fontSize.toInt()}',
              style: const TextStyle(
                fontFamily: 'IBM',
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopControlsSection() {
    final hasQuota = _quota != null && !_quota!.hasSubscription;
    final hasExam = _generatedExam != null && _generatedExam!.isNotEmpty;

    if (!hasQuota && !hasExam) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasQuota) ...[
            SubscriptionLimitHint(
              snapshot: _quota,
              compact: true,
              onSubscribed: _loadQuota,
            ),
            if (hasExam) const SizedBox(height: 8),
          ],
          if (hasExam)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFF10B981).withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.quiz_rounded,
                    color: Color(0xFF059669),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'امتحان جاهز (${_generatedExam!.length} أسئلة)',
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF065F46),
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: () => _openQuiz(_generatedExam!),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    child: const Text(
                      'ابدأ الامتحان',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPageThumbnail(int index) {
    final imgPath =
        (widget.imagePaths != null && index < widget.imagePaths!.length)
        ? widget.imagePaths![index]
        : null;
    if (imgPath != null) {
      return Image.file(File(imgPath), fit: BoxFit.cover);
    }

    final thumbBytes = _pageThumbnails[index];
    if (thumbBytes != null) {
      return Image.memory(thumbBytes, fit: BoxFit.cover);
    }

    if (widget.pdfPath != null && !_loadingThumbnails.contains(index)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadPageThumbnail(index);
      });
    }

    return Center(
      child: widget.pdfPath != null
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 1.8),
            )
          : Text(
              '${index + 1}',
              style: const TextStyle(
                fontFamily: 'IBM',
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF475569),
              ),
            ),
    );
  }

  Widget _buildPagesDropdown(int visibleCount, bool isLimitReached) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxDropdownHeight = _isPagesExpanded
        ? (screenHeight * 0.48).clamp(260.0, 460.0)
        : 210.0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      constraints: BoxConstraints(maxHeight: maxDropdownHeight),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: [
                Text(
                  'عرض $visibleCount من $_totalPageCount',
                  style: const TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _loading ? null : _selectUpToMaxAll,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'تحديد أول 3',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() {
                    _isPagesExpanded = !_isPagesExpanded;
                    if (_isPagesExpanded && _visiblePagesCount < 9) {
                      _visiblePagesCount = 9.clamp(0, _totalPageCount);
                    }
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _isPagesExpanded
                              ? Icons.close_fullscreen_rounded
                              : Icons.open_in_full_rounded,
                          size: 14,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _isPagesExpanded ? 'تصغير' : 'تكبير',
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: _isPagesExpanded
                ? GridView.builder(
                    controller: _dropdownScrollController,
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(8),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 0.7,
                        ),
                    itemCount:
                        visibleCount + (visibleCount < _totalPageCount ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == visibleCount) {
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setState(() {
                            _visiblePagesCount =
                                (_visiblePagesCount + _pageBatchSize).clamp(
                                  0,
                                  _totalPageCount,
                                );
                          }),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: AppColors.primary.withValues(alpha: 0.3),
                              ),
                            ),
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.expand_more_rounded,
                                  color: AppColors.primary,
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'تحميل المزيد',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: 'IBM',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      final selected = _selectedPages.contains(index);
                      final isDisabled = !selected && isLimitReached;
                      return Opacity(
                        opacity: isDisabled ? 0.45 : 1.0,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: (_loading || isDisabled)
                              ? null
                              : () => _togglePage(index),
                          child: Container(
                            decoration: BoxDecoration(
                              color: selected
                                  ? AppColors.primary.withValues(alpha: 0.08)
                                  : isDisabled
                                  ? const Color(0xFFF1F5F9)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                width: selected ? 1.8 : 1,
                                color: selected
                                    ? AppColors.primary
                                    : AppColors.border,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                Expanded(
                                  child: Container(
                                    width: double.infinity,
                                    color: Colors.white,
                                    child: _buildPageThumbnail(index),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  color: selected
                                      ? AppColors.primary.withValues(alpha: 0.1)
                                      : const Color(0xFFF8FAFC),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'ص ${index + 1}',
                                          style: TextStyle(
                                            fontFamily: 'IBM',
                                            fontSize: 11,
                                            fontWeight: selected
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                            color: isDisabled
                                                ? AppColors.textMuted
                                                : const Color(0xFF1E293B),
                                          ),
                                        ),
                                      ),
                                      Icon(
                                        selected
                                            ? Icons.check_circle_rounded
                                            : isDisabled
                                            ? Icons.block_rounded
                                            : Icons.radio_button_unchecked,
                                        size: 15,
                                        color: selected
                                            ? AppColors.primary
                                            : AppColors.textMuted,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  )
                : ListView.separated(
                    controller: _dropdownScrollController,
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(8),
                    itemCount:
                        visibleCount + (visibleCount < _totalPageCount ? 1 : 0),
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      if (index == visibleCount) {
                        return TextButton.icon(
                          onPressed: () => setState(() {
                            _visiblePagesCount =
                                (_visiblePagesCount + _pageBatchSize).clamp(
                                  0,
                                  _totalPageCount,
                                );
                          }),
                          icon: const Icon(Icons.expand_more_rounded, size: 18),
                          label: const Text(
                            'تحميل المزيد من الصفحات',
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        );
                      }
                      final selected = _selectedPages.contains(index);
                      final isDisabled = !selected && isLimitReached;

                      return Opacity(
                        opacity: isDisabled ? 0.45 : 1.0,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: (_loading || isDisabled)
                              ? null
                              : () => _togglePage(index),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? AppColors.primary.withValues(alpha: 0.08)
                                  : isDisabled
                                  ? const Color(0xFFF1F5F9)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: selected
                                    ? AppColors.primary
                                    : AppColors.border,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: _buildPageThumbnail(index),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'صفحة ${index + 1}',
                                    style: TextStyle(
                                      fontFamily: 'IBM',
                                      fontSize: 12.5,
                                      fontWeight: selected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: isDisabled
                                          ? AppColors.textMuted
                                          : const Color(0xFF1E293B),
                                    ),
                                  ),
                                ),
                                Icon(
                                  selected
                                      ? Icons.check_box_rounded
                                      : isDisabled
                                      ? Icons.block_rounded
                                      : Icons.check_box_outline_blank_rounded,
                                  color: selected
                                      ? AppColors.primary
                                      : AppColors.textMuted,
                                  size: 20,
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
    );
  }

  Widget _buildRecentConversationsList() {
    return Container(
      constraints: const BoxConstraints(maxHeight: 180),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.all(8),
        itemCount: _recentConversations.length,
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (context, idx) {
          final item = _recentConversations[idx];
          final itemTitle = item['title']?.toString() ?? 'محادثة محفوظة';
          final preview = item['answer']?.toString() ?? '';
          final pages =
              (item['pages'] as List?)?.map((e) => e.toString()).toList() ??
              const <String>[];
          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _openCachedConversation(item),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        size: 14,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          itemTitle,
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                      if (pages.isNotEmpty)
                        Text(
                          'ص ${pages.join('، ')}',
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 10.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                  if (preview.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      preview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11.5,
                        color: Color(0xFF475569),
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.primary.withValues(alpha: 0.14),
                    AppColors.primaryDark.withValues(alpha: 0.08),
                  ],
                ),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.auto_awesome_rounded,
                size: 34,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'مرحباً بك في مساعد الدراسة الذكي',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'اختر حتى 3 صفحات من الأسفل ثم اضغط على تلخيص، أهم النقاط، أو امتحان — أو اكتب سؤالك الدراسي.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 13,
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUserBubble(_ChatMessage msg) {
    final textDir = PdfAssistantChatScreen.detectTextDirection(msg.text);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12, left: 42),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [AppColors.primary, AppColors.primaryDark],
          ),
          borderRadius: const BorderRadiusDirectional.only(
            topStart: Radius.circular(18),
            topEnd: Radius.circular(18),
            bottomEnd: Radius.circular(18),
            bottomStart: Radius.circular(4),
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.18),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Directionality(
          textDirection: textDir,
          child: Text(
            msg.text,
            textAlign: TextAlign.start,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: _fontSize,
              color: Colors.white,
              height: 1.55,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAssistantBubble(_ChatMessage msg, int messageIndex) {
    if (msg.isError) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12, right: 20),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFFECACA)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: AppColors.error,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    msg.text,
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: _fontSize,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF991B1B),
                    ),
                  ),
                ),
              ],
            ),
            if (msg.retryAction != null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton.icon(
                  onPressed: _loading ? null : () => msg.retryAction!(),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.error,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text(
                    'حاول مرة أخرى',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    final textDir = PdfAssistantChatScreen.detectTextDirection(msg.text);
    final isSaved = _savedMessageIndices.contains(messageIndex);

    return Container(
      margin: const EdgeInsets.only(bottom: 12, right: 20),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadiusDirectional.only(
          topStart: Radius.circular(18),
          topEnd: Radius.circular(18),
          bottomStart: Radius.circular(18),
          bottomEnd: Radius.circular(4),
        ),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.auto_awesome_rounded,
                      size: 13,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      msg.badgeTitle ?? 'المساعد الذكي',
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (!msg.isUnrelated)
                FilledButton.tonalIcon(
                  onPressed: _loading ? null : () => _summarizeMore(msg.text),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary.withValues(alpha: 0.1),
                    foregroundColor: AppColors.primaryDark,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  icon: const Icon(Icons.compress_rounded, size: 15),
                  label: const Text(
                    'لخص أكتر',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              if (widget.onSaveSummary != null && !msg.isUnrelated) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: isSaved ? 'تم الحفظ' : 'حفظ الملخص',
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: isSaved
                      ? null
                      : () async {
                          await widget.onSaveSummary!(
                            _selectedPages.toList()..sort(),
                            msg.text,
                          );
                          if (mounted) {
                            setState(
                              () => _savedMessageIndices.add(messageIndex),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'تم حفظ الملخص في الكاش ومع الملف.',
                                ),
                              ),
                            );
                          }
                        },
                  icon: Icon(
                    isSaved
                        ? Icons.check_circle_rounded
                        : Icons.bookmark_add_outlined,
                    size: 18,
                    color: isSaved ? AppColors.success : AppColors.primary,
                  ),
                ),
              ],
              const SizedBox(width: 2),
              IconButton(
                tooltip: 'نسخ',
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: msg.text));
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('تم نسخ الرد')));
                },
                icon: const Icon(
                  Icons.copy_outlined,
                  size: 17,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Directionality(
            textDirection: textDir,
            child: SelectableText(
              msg.text,
              textAlign: TextAlign.start,
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: _fontSize,
                color: const Color(0xFF1E293B),
                height: 1.65,
              ),
            ),
          ),
          if (msg.showInteractiveExamHint && !msg.isUnrelated) ...[
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _loading ? null : _onExamModeTapped,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.28),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.quiz_outlined,
                      size: 19,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'تريد اختبار تفاعلي؟',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'ابدأ الآن',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (msg.isUnrelated && msg.retryAction != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'ربما حدث خطأ أدى لهذا، تريد المحاولة مجدداً؟',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF92400E),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _loading ? null : () => msg.retryAction!(),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text(
                      'حاول مرة أخرى',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLoadingBubble() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12, right: 20),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'جاري تحليل الصفحات وتجهيز الإجابة...',
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: _cancelActiveRequest,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.error,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.stop_circle_outlined, size: 16),
            label: const Text(
              'إيقاف',
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputSection(int visibleCount, bool isLimitReached) {
    final quickPrompts = [
      ('بسّط الشرح', 'بسّط الشرح بأسلوب سهل ومباشر للطالب.'),
      ('أعطني مثالاً', 'أعطني مثالاً تطبيقياً يوضح هذا الجزء.'),
      ('سؤال تدريبي', 'اكتب لي سؤالاً تدريبياً مع إجابته على هذا الجزء.'),
    ];
    final bottomModes = _ChatAiMode.values;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: EdgeInsets.fromLTRB(
        14,
        8,
        14,
        MediaQuery.paddingOf(context).bottom + 12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_isPagesDropdownOpen && _totalPageCount > 1) ...[
            _buildPagesDropdown(visibleCount, isLimitReached),
            const SizedBox(height: 8),
          ],
          if (_showRecentConversations && _recentConversations.isNotEmpty) ...[
            _buildRecentConversationsList(),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              if (_totalPageCount > 1)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() {
                      _isPagesDropdownOpen = !_isPagesDropdownOpen;
                      if (_isPagesDropdownOpen) {
                        _showRecentConversations = false;
                      }
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: _isPagesDropdownOpen
                            ? AppColors.primary.withValues(alpha: 0.08)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.collections_outlined,
                            size: 15,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'الصفحات (${_selectedPages.length}/$_maxSelectedPages) من $_totalPageCount',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                          ),
                          Icon(
                            _isPagesDropdownOpen
                                ? Icons.keyboard_arrow_down_rounded
                                : Icons.keyboard_arrow_up_rounded,
                            size: 17,
                            color: AppColors.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_totalPageCount > 1 && _recentConversations.isNotEmpty)
                const SizedBox(width: 8),
              if (_recentConversations.isNotEmpty)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() {
                    _showRecentConversations = !_showRecentConversations;
                    if (_showRecentConversations) _isPagesDropdownOpen = false;
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: _showRecentConversations
                          ? AppColors.primary.withValues(alpha: 0.08)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.history_rounded,
                          size: 15,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'السجل (${_recentConversations.length})',
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final mode in bottomModes) ...[
                if (mode != bottomModes.first) const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: _loading
                        ? null
                        : () {
                            if (mode == _ChatAiMode.exam) {
                              _onExamModeTapped();
                              return;
                            }
                            _runModeOrQuestion(
                              mode.prompt,
                              badgeTitle: mode.label,
                              userBubbleText:
                                  '${mode.label} للصفحات المحددة (${_selectedPages.length})',
                              checkCache: true,
                            );
                          },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(mode.icon, size: 15, color: AppColors.primary),
                          const SizedBox(width: 5),
                          Text(
                            mode.label,
                            style: const TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (_messages.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: quickPrompts.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, idx) {
                  final item = quickPrompts[idx];
                  return ActionChip(
                    onPressed: _loading
                        ? null
                        : () => _runModeOrQuestion(
                            item.$2,
                            userBubbleText: item.$1,
                            isQuickAction: true,
                          ),
                    backgroundColor: const Color(0xFFF8FAFC),
                    side: BorderSide(
                      color: AppColors.primary.withValues(alpha: 0.25),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    label: Text(
                      item.$1,
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primaryDark,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _inputController,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _loading
                      ? null
                      : (v) => _runModeOrQuestion(v, isCustomQuestion: true),
                  onChanged: (_) {
                    if (_validationError != null) {
                      setState(() => _validationError = null);
                    }
                  },
                  decoration: InputDecoration(
                    hintText: 'اكتب سؤالك عن الصفحات المحددة...',
                    errorText: _validationError,
                    hintStyle: const TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 13,
                      color: AppColors.textMuted,
                    ),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _loading
                    ? _cancelActiveRequest
                    : () => _runModeOrQuestion(
                        _inputController.text,
                        isCustomQuestion: true,
                      ),
                style: FilledButton.styleFrom(
                  backgroundColor: _loading
                      ? AppColors.error
                      : AppColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Icon(
                  _loading ? Icons.stop_rounded : Icons.send_rounded,
                  size: 20,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
