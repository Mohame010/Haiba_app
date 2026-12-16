import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../core/services/feature_quota_service.dart';
import '../../../../core/widgets/subscription_limit_hint.dart';
import '../../../../core/widgets/typewriter_text.dart';
import '../../../core/theme/app_colors.dart';
import '../../../novels/data/novels_repository.dart';
import '../../../novels/domain/novel_entities.dart';
import '../../../novels/presentation/widgets/novel_chapter_quiz_screen.dart';
import '../../../novels/presentation/widgets/novel_subscription_sheet.dart';
import '../../data/ai_assistant_service.dart';
import '../../data/study_ai_conversation_cache.dart';
import '../screens/pdf_assistant_chat_screen.dart';

enum _PdfAiMode {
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
  exam(
    'امتحان',
    Icons.quiz_outlined,
    'Do NOT use any interactive quiz or Canvas. Return ONLY a JSON Array of 5 multiple-choice questions where the questions, options, and explanations are ALL in English, with NO intro or extra text, in this exact format:\n'
        '[{"question":"Question in English?","options":["Option A","Option B","Option C","Option D"],"correctIndex":0,"explanation":"Short explanation in English"}]',
  );

  const _PdfAiMode(this.label, this.icon, this.prompt);
  final String label;
  final IconData icon;
  final String prompt;
}

class PdfPageAssistantSheet extends StatefulWidget {
  const PdfPageAssistantSheet({
    super.key,
    required this.pageText,
    this.pagesTexts,
    this.imagePaths,
    this.totalPages,
    this.onExtractPageText,
    this.onSaveSummary,
    this.onSaveExam,
    this.onExamCompleted,
    this.savedExamQuestions,
    this.cacheKey,
    this.documentTitle = 'صفحات الدراسة',
  });

  final String pageText;
  final Map<int, String>? pagesTexts;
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

  @override
  State<PdfPageAssistantSheet> createState() => _PdfPageAssistantSheetState();
}

class _PdfPageAssistantSheetState extends State<PdfPageAssistantSheet> {
  static const int _maxSelectedPages = 3;
  static const int _pageBatchSize = 4;

  final _question = TextEditingController();
  final _dropdownScrollController = ScrollController();
  AiAssistantService? _session;
  OverlayEntry? _sessionOverlay;
  FeatureQuotaSnapshot? _quota;
  String? _answer;
  List<NovelChapterQuestion>? _generatedExam;
  String? _error;
  String? _validationError;
  String? _activeTitle;
  String? _lastQuestion;
  String? _lastTitle;
  bool _lastIsCustomQuestion = false;
  bool _lastIsExam = false;
  String _lastCombinedText = '';
  double _answerFontSize = 14.0;
  int _requestGeneration = 0;
  bool _loading = false;
  bool _answerExpanded = false;
  bool _answerAnimated = false;
  bool _savedSummary = false;
  bool _isPagesDropdownOpen = false;
  bool _showRecentConversations = false;
  int _visiblePagesCount = _pageBatchSize;
  late final Map<int, String> _mutablePagesTexts;
  late final int _totalPageCount;
  final Set<int> _selectedPages = <int>{};
  List<Map<String, dynamic>> _recentConversations = [];
  File? _historyFile;

  @override
  void initState() {
    super.initState();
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

    _dropdownScrollController.addListener(_onDropdownScroll);
    _loadQuota();
    _loadRecentConversations();
  }

  String get _docHistoryKey {
    final raw = (widget.cacheKey ?? widget.documentTitle).trim();
    return md5.convert(utf8.encode(raw)).toString();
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
  }) async {
    try {
      if (_historyFile == null) {
        final dir = await getApplicationSupportDirectory();
        _historyFile = File('${dir.path}/ai_assistant_history_v1.json');
      }
      final cleanAnswer = answer.trim();
      if (cleanAnswer.isEmpty) return;

      final entry = <String, dynamic>{
        'title': title,
        'answer': cleanAnswer,
        'pages': pages.map((p) => p + 1).toList(),
        'createdAt': DateTime.now().toIso8601String(),
      };

      final updated = <Map<String, dynamic>>[
        entry,
        ..._recentConversations.where(
          (e) => e['title'] != title || e['answer'] != cleanAnswer,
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

  void _openCachedConversation(Map<String, dynamic> item) {
    final title = item['title']?.toString() ?? 'محادثة محفوظة';
    final answer = item['answer']?.toString() ?? '';
    if (answer.isEmpty) return;
    setState(() {
      _loading = false;
      _error = null;
      _activeTitle = title;
      _answer = answer;
      _answerAnimated = true;
      _answerExpanded = true;
      _savedSummary = true;
      _showRecentConversations = false;
    });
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

  Future<void> _loadQuota() async {
    final s = await FeatureQuotaService.instance.getStatus(
      LimitedFeature.pdfAi,
    );
    if (mounted) setState(() => _quota = s);
  }

  Future<String> _ensureAndBuildCombinedSelectedText() async {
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
    if (_mutablePagesTexts.isEmpty) return widget.pageText;
    return ordered
        .where((idx) => (_mutablePagesTexts[idx]?.trim().isNotEmpty ?? false))
        .map((idx) => '--- صفحة ${idx + 1} ---\n${_mutablePagesTexts[idx]}')
        .join('\n\n')
        .trim();
  }

  String _examIdFor(List<NovelChapterQuestion> questions) {
    final raw = questions.map((q) => q.question).join('|');
    return 'study_exam_${md5.convert(utf8.encode(raw)).toString()}';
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

  static String _buildExamPrompt(int count) {
    final safeCount = count.clamp(1, 100);
    return 'Do NOT use any interactive quiz or Canvas. Return ONLY a JSON Array of $safeCount multiple-choice questions where the questions, options, and explanations are ALL in English, with NO intro or extra text, in this exact format:\n'
        '[{"question":"Question in English?","options":["Option A","Option B","Option C","Option D"],"correctIndex":0,"explanation":"Short explanation in English"}]';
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

    if (_totalPageCount > 1 && !_isPagesDropdownOpen) {
      setState(() => _isPagesDropdownOpen = true);
    }
    await _ask(
      _buildExamPrompt(chosenCount),
      title: 'امتحان ($chosenCount سؤال)',
      isExam: true,
      examQuestionCount: chosenCount,
    );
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

  Future<void> _ask(
    String question, {
    String? title,
    bool isCustomQuestion = false,
    bool isExam = false,
    int examQuestionCount = 5,
  }) async {
    if (_loading) return;

    if (isCustomQuestion) {
      final err = AiAssistantService.validateStudyQuestion(question);
      if (err != null) {
        setState(() => _validationError = err);
        return;
      }
    }
    setState(() => _validationError = null);

    if (!isCustomQuestion &&
        !isExam &&
        title != null &&
        title != 'ملخص أكثر إيجازاً') {
      final orderedPages1Based = (_selectedPages.toList()..sort())
          .map((p) => p + 1)
          .toList();
      final cached = _findCachedAnswer(
        title: title,
        orderedPages1Based: orderedPages1Based,
      );
      if (cached != null) {
        setState(() {
          _loading = false;
          _error = null;
          _activeTitle = title;
          _answer = cached;
          _answerAnimated = true;
          _answerExpanded = true;
          _savedSummary = true;
        });
        return;
      }
    }

    setState(() {
      _loading = true;
      _answer = null;
      _error = null;
      _answerAnimated = false;
      _answerExpanded = false;
      _savedSummary = false;
      _activeTitle = title ?? 'الإجابة';
      _lastQuestion = question;
      _lastTitle = title;
      _lastIsCustomQuestion = isCustomQuestion;
      _lastIsExam = isExam;
    });

    final gen = ++_requestGeneration;

    final combinedText = await _ensureAndBuildCombinedSelectedText();
    if (!mounted || gen != _requestGeneration) return;
    _lastCombinedText = combinedText;
    if (combinedText.trim().isEmpty) {
      setState(() {
        _loading = false;
        _error = 'لا يوجد نص واضح في الصفحات المحددة.';
      });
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

    final contextToUse = isExam
        ? combinedText
        : await StudyAiConversationCache.instance.buildContinuousContext(
            docKey: _docHistoryKey,
            currentQuestion: question,
            pagesContent: combinedText,
          );
    if (!mounted || gen != _requestGeneration) return;

    final session = AiAssistantService();
    final overlayEntry = OverlayEntry(
      builder: (_) => Positioned(
        width: 1,
        height: 1,
        child: Opacity(
          opacity: 0,
          child: WebViewWidget(controller: session.controller),
        ),
      ),
    );
    var inserted = false;
    _session = session;
    _sessionOverlay = overlayEntry;
    try {
      Overlay.of(context, rootOverlay: true).insert(overlayEntry);
      inserted = true;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || gen != _requestGeneration) return;
      final isLargeExam = isExam && examQuestionCount > 15;
      final rawAnswer = await session
          .ask(
            question,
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
          rawAnswer,
          chapterId: examId,
        );
        if (widget.onSaveExam != null) {
          await widget.onSaveExam!(orderedPages, parsed);
        }
        if (mounted && gen == _requestGeneration) {
          setState(() => _generatedExam = parsed);
        }
        return;
      }

      final answer = AiAssistantService.sanitizeModelOutput(rawAnswer);
      if (mounted && gen == _requestGeneration) {
        setState(() => _answer = answer);
        final orderedPages = _selectedPages.toList()..sort();
        unawaited(
          StudyAiConversationCache.instance.recordTurn(
            docKey: _docHistoryKey,
            question: question,
            answer: answer,
            pages1Based: orderedPages.map((p) => p + 1).toList(),
          ),
        );
        unawaited(
          _saveConversationToCache(
            title: title ?? 'الإجابة',
            answer: answer,
            pages: orderedPages,
          ),
        );
      }
    } catch (e, st) {
      debugPrint('[PdfPageAssistantSheet] AI request failed: $e\n$st');
      if (mounted && gen == _requestGeneration) {
        setState(() => _error = 'حدثت مشكلة، حاول مرة ثانية.');
      }
    } finally {
      if (inserted) {
        overlayEntry.remove();
        overlayEntry.dispose();
      }
      if (_sessionOverlay == overlayEntry) _sessionOverlay = null;
      if (_session == session) _session = null;
      unawaited(session.close());
      if (mounted && gen == _requestGeneration) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  void _cancelActiveRequest() {
    if (!_loading) return;
    _requestGeneration++;
    final activeOverlay = _sessionOverlay;
    _sessionOverlay = null;
    if (activeOverlay != null) {
      activeOverlay.remove();
      activeOverlay.dispose();
    }
    final activeSession = _session;
    _session = null;
    if (activeSession != null) {
      unawaited(activeSession.close());
    }
    setState(() => _loading = false);
  }

  Future<void> _retryLastRequest() async {
    final q = _lastQuestion;
    if (q == null || q.trim().isEmpty) return;
    await _ask(
      q,
      title: _lastTitle,
      isCustomQuestion: _lastIsCustomQuestion,
      isExam: _lastIsExam,
    );
  }

  void _openFollowUpChat(String answerText) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PdfAssistantChatScreen(
          initialAnswer: answerText,
          studyContext: _lastCombinedText.isNotEmpty
              ? _lastCombinedText
              : widget.pageText,
          documentTitle: widget.documentTitle,
          initialFontSize: _answerFontSize,
        ),
      ),
    );
  }

  @override
  void dispose() {
    if (_sessionOverlay != null) {
      _sessionOverlay!.remove();
      _sessionOverlay!.dispose();
      _sessionOverlay = null;
    }
    if (_session != null) unawaited(_session!.close());
    _dropdownScrollController.dispose();
    _question.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final answerText = _answer ?? '';
    final isLongAnswer = answerText.length > 260;
    final isUnrelatedAnswer =
        _answer != null &&
        PdfAssistantChatScreen.isUnrelatedResponse(answerText);
    final visibleCount = _visiblePagesCount.clamp(0, _totalPageCount);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final isLimitReached = _selectedPages.length >= _maxSelectedPages;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        top: true,
        bottom: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: screenHeight * 0.94),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.bottomCenter,
            child: Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: EdgeInsets.only(
                left: 18,
                right: 18,
                top: 12,
                bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(
                                    alpha: 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.auto_awesome_rounded,
                                  color: AppColors.primary,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'مساعد الدراسة الذكي',
                                      style: TextStyle(
                                        fontFamily: 'IBM',
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                    Text(
                                      'اختر حتى 3 صفحات • اسأل عن أي جزء في الدرس',
                                      style: TextStyle(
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
                          const SizedBox(height: 10),
                          if (_quota != null && !_quota!.hasSubscription) ...[
                            SubscriptionLimitHint(
                              snapshot: _quota,
                              compact: true,
                              onSubscribed: _loadQuota,
                            ),
                            const SizedBox(height: 10),
                          ],

                          // Collapsible Dropdown with Paginated Page Thumbnails (4 at a time + Load More / Scroll)
                          if (_totalPageCount > 1) ...[
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => setState(
                                () => _isPagesDropdownOpen =
                                    !_isPagesDropdownOpen,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: AppColors.primary.withValues(
                                      alpha: 0.3,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.collections_outlined,
                                      size: 18,
                                      color: AppColors.primary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'الصفحات المحددة (${_selectedPages.length}/$_maxSelectedPages) من $_totalPageCount',
                                        style: const TextStyle(
                                          fontFamily: 'IBM',
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF1E293B),
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      _isPagesDropdownOpen
                                          ? Icons.keyboard_arrow_up_rounded
                                          : Icons.keyboard_arrow_down_rounded,
                                      color: AppColors.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_isPagesDropdownOpen) ...[
                              const SizedBox(height: 8),
                              Container(
                                constraints: const BoxConstraints(
                                  maxHeight: 230,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      child: Row(
                                        children: [
                                          Text(
                                            'عرض $visibleCount من $_totalPageCount',
                                            style: const TextStyle(
                                              fontFamily: 'IBM',
                                              fontSize: 11,
                                              color: Color(0xFF64748B),
                                            ),
                                          ),
                                          const Spacer(),
                                          TextButton(
                                            onPressed: _loading
                                                ? null
                                                : _selectUpToMaxAll,
                                            style: TextButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                  ),
                                              minimumSize: Size.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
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
                                        ],
                                      ),
                                    ),
                                    const Divider(height: 1),
                                    Flexible(
                                      child: ListView.separated(
                                        controller: _dropdownScrollController,
                                        shrinkWrap: true,
                                        padding: const EdgeInsets.all(8),
                                        itemCount:
                                            visibleCount +
                                            (visibleCount < _totalPageCount
                                                ? 1
                                                : 0),
                                        separatorBuilder: (_, _) =>
                                            const SizedBox(height: 6),
                                        itemBuilder: (context, index) {
                                          if (index == visibleCount) {
                                            return TextButton.icon(
                                              onPressed: () => setState(() {
                                                _visiblePagesCount =
                                                    (_visiblePagesCount +
                                                            _pageBatchSize)
                                                        .clamp(
                                                          0,
                                                          _totalPageCount,
                                                        );
                                              }),
                                              icon: const Icon(
                                                Icons.expand_more_rounded,
                                                size: 18,
                                              ),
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
                                          final selected = _selectedPages
                                              .contains(index);
                                          final isDisabled =
                                              !selected && isLimitReached;
                                          final imgPath =
                                              (widget.imagePaths != null &&
                                                  index <
                                                      widget.imagePaths!.length)
                                              ? widget.imagePaths![index]
                                              : null;
                                          return Opacity(
                                            opacity: isDisabled ? 0.45 : 1.0,
                                            child: InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              onTap: (_loading || isDisabled)
                                                  ? null
                                                  : () => _togglePage(index),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 6,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: selected
                                                      ? AppColors.primary
                                                            .withValues(
                                                              alpha: 0.08,
                                                            )
                                                      : isDisabled
                                                      ? const Color(0xFFF1F5F9)
                                                      : Colors.white,
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                  border: Border.all(
                                                    color: selected
                                                        ? AppColors.primary
                                                        : const Color(
                                                            0xFFE2E8F0,
                                                          ),
                                                  ),
                                                ),
                                                child: Row(
                                                  children: [
                                                    // Small thumbnail widget
                                                    Container(
                                                      width: 36,
                                                      height: 44,
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                          0xFFE2E8F0,
                                                        ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              6,
                                                            ),
                                                      ),
                                                      clipBehavior:
                                                          Clip.antiAlias,
                                                      child: imgPath != null
                                                          ? Image.file(
                                                              File(imgPath),
                                                              fit: BoxFit.cover,
                                                            )
                                                          : Center(
                                                              child: Text(
                                                                '${index + 1}',
                                                                style: const TextStyle(
                                                                  fontFamily:
                                                                      'IBM',
                                                                  fontSize: 12,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w800,
                                                                  color: Color(
                                                                    0xFF475569,
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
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
                                                              ? const Color(
                                                                  0xFF94A3B8,
                                                                )
                                                              : const Color(
                                                                  0xFF1E293B,
                                                                ),
                                                        ),
                                                      ),
                                                    ),
                                                    Icon(
                                                      selected
                                                          ? Icons
                                                                .check_box_rounded
                                                          : isDisabled
                                                          ? Icons.block_rounded
                                                          : Icons
                                                                .check_box_outline_blank_rounded,
                                                      color: selected
                                                          ? AppColors.primary
                                                          : const Color(
                                                              0xFF94A3B8,
                                                            ),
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
                              ),
                            ],
                            const SizedBox(height: 12),
                          ],

                          Row(
                            children: [
                              for (final mode in _PdfAiMode.values) ...[
                                if (mode != _PdfAiMode.values.first)
                                  const SizedBox(width: 8),
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: _loading
                                        ? null
                                        : () {
                                            if (mode == _PdfAiMode.exam) {
                                              _onExamModeTapped();
                                              return;
                                            }
                                            if (_totalPageCount > 1 &&
                                                !_isPagesDropdownOpen) {
                                              setState(
                                                () =>
                                                    _isPagesDropdownOpen = true,
                                              );
                                            }
                                            _ask(
                                              mode.prompt,
                                              title: mode.label,
                                            );
                                          },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: AppColors.primary.withValues(
                                            alpha: 0.25,
                                          ),
                                        ),
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            mode.icon,
                                            size: 19,
                                            color: AppColors.primary,
                                          ),
                                          const SizedBox(height: 5),
                                          Text(
                                            mode.label,
                                            textAlign: TextAlign.center,
                                            maxLines: 2,
                                            style: const TextStyle(
                                              fontFamily: 'IBM',
                                              fontSize: 11,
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
                          if (_recentConversations.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => setState(
                                () => _showRecentConversations =
                                    !_showRecentConversations,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: AppColors.primary.withValues(
                                      alpha: 0.22,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.history_rounded,
                                      size: 18,
                                      color: AppColors.primary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'آخر المحادثات (${_recentConversations.length})',
                                        style: const TextStyle(
                                          fontFamily: 'IBM',
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF1E293B),
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      _showRecentConversations
                                          ? Icons.keyboard_arrow_up_rounded
                                          : Icons.keyboard_arrow_down_rounded,
                                      color: AppColors.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_showRecentConversations) ...[
                              const SizedBox(height: 8),
                              Container(
                                constraints: const BoxConstraints(
                                  maxHeight: 200,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: ListView.separated(
                                  shrinkWrap: true,
                                  padding: const EdgeInsets.all(8),
                                  itemCount: _recentConversations.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 6),
                                  itemBuilder: (context, idx) {
                                    final item = _recentConversations[idx];
                                    final itemTitle =
                                        item['title']?.toString() ??
                                        'محادثة محفوظة';
                                    final preview =
                                        item['answer']?.toString() ?? '';
                                    final pages =
                                        (item['pages'] as List?)
                                            ?.map((e) => e.toString())
                                            .toList() ??
                                        const <String>[];
                                    return InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () =>
                                          _openCachedConversation(item),
                                      child: Container(
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFE2E8F0),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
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
                                                      fontWeight:
                                                          FontWeight.w800,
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
                                                      color: Color(0xFF64748B),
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
                              ),
                            ],
                          ],
                          if (_generatedExam != null &&
                              _generatedExam!.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: const Color(
                                    0xFF10B981,
                                  ).withValues(alpha: 0.35),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.quiz_rounded,
                                    color: Color(0xFF059669),
                                    size: 22,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'امتحان جاهز (${_generatedExam!.length} أسئلة)',
                                          style: const TextStyle(
                                            fontFamily: 'IBM',
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF065F46),
                                          ),
                                        ),
                                        const Text(
                                          'محفوظ مع الملف — النقاط تُحسب في المحاولة الأولى فقط',
                                          style: TextStyle(
                                            fontFamily: 'IBM',
                                            fontSize: 11,
                                            color: Color(0xFF047857),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  FilledButton(
                                    onPressed: () => _openQuiz(_generatedExam!),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF059669),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    child: const Text(
                                      'ابدأ الامتحان',
                                      style: TextStyle(
                                        fontFamily: 'IBM',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          TextField(
                            controller: _question,
                            maxLines: 2,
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
                                fontSize: 12.5,
                                color: Color(0xFF94A3B8),
                              ),
                              filled: true,
                              fillColor: const Color(0xFFF8FAFC),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                  color: Color(0xFFE2E8F0),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            onPressed: _loading
                                ? null
                                : () => _ask(
                                    _question.text,
                                    title: 'إجابة المساعد',
                                    isCustomQuestion: true,
                                  ),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(Icons.send_rounded, size: 17),
                            label: const Text(
                              'إرسال السؤال',
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (_loading) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Text(
                                      'جاري تحليل الصفحات وتجهيز الرد...',
                                      style: TextStyle(
                                        fontFamily: 'IBM',
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: _cancelActiveRequest,
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.error,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: const Icon(
                                      Icons.stop_circle_outlined,
                                      size: 16,
                                    ),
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
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF2F2),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFFECACA),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.error_outline_rounded,
                                        color: AppColors.error,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _error!,
                                          style: const TextStyle(
                                            fontFamily: 'IBM',
                                            color: AppColors.error,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  FilledButton.icon(
                                    onPressed: _loading
                                        ? null
                                        : _retryLastRequest,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: AppColors.error,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 17,
                                    ),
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
                          if (_answer != null) ...[
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: AppColors.primary.withValues(
                                    alpha: 0.25,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.primary.withValues(
                                            alpha: 0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          _activeTitle ?? 'النتيجة',
                                          style: const TextStyle(
                                            fontFamily: 'IBM',
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ),
                                      const Spacer(),
                                      if (widget.onSaveSummary != null)
                                        TextButton.icon(
                                          onPressed: _savedSummary
                                              ? null
                                              : () async {
                                                  await widget.onSaveSummary!(
                                                    _selectedPages.toList()
                                                      ..sort(),
                                                    answerText,
                                                  );
                                                  if (mounted) {
                                                    setState(
                                                      () =>
                                                          _savedSummary = true,
                                                    );
                                                    ScaffoldMessenger.of(
                                                      context,
                                                    ).showSnackBar(
                                                      const SnackBar(
                                                        content: Text(
                                                          'تم حفظ الملخص في الكاش ومع الملف.',
                                                        ),
                                                      ),
                                                    );
                                                  }
                                                },
                                          icon: Icon(
                                            _savedSummary
                                                ? Icons.check_circle_rounded
                                                : Icons.bookmark_add_outlined,
                                            size: 17,
                                          ),
                                          label: Text(
                                            _savedSummary ? 'تم الحفظ' : 'حفظ',
                                            style: const TextStyle(
                                              fontFamily: 'IBM',
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      IconButton(
                                        tooltip: 'نسخ الرد',
                                        onPressed: () {
                                          Clipboard.setData(
                                            ClipboardData(text: answerText),
                                          );
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            const SnackBar(
                                              content: Text('تم نسخ الرد'),
                                            ),
                                          );
                                        },
                                        icon: const Icon(
                                          Icons.copy_outlined,
                                          size: 18,
                                          color: Color(0xFF475569),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (!isUnrelatedAnswer) ...[
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        FilledButton.tonalIcon(
                                          onPressed: _loading
                                              ? null
                                              : () => _ask(
                                                  'لخّص هذه الإجابة بشكل أكثر إيجازاً ووضوحاً في نقاط سريعة:\n\n$answerText',
                                                  title: 'ملخص أكثر إيجازاً',
                                                ),
                                          style: FilledButton.styleFrom(
                                            backgroundColor: AppColors.primary
                                                .withValues(alpha: 0.12),
                                            foregroundColor:
                                                AppColors.primaryDark,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 6,
                                            ),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.compress_rounded,
                                            size: 16,
                                          ),
                                          label: const Text(
                                            'لخص أكتر',
                                            style: TextStyle(
                                              fontFamily: 'IBM',
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              _openFollowUpChat(answerText),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: AppColors.primary,
                                            side: BorderSide(
                                              color: AppColors.primary
                                                  .withValues(alpha: 0.35),
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 6,
                                            ),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.chat_bubble_outline_rounded,
                                            size: 15,
                                          ),
                                          label: const Text(
                                            'اسأل المساعد عن الإجابة',
                                            style: TextStyle(
                                              fontFamily: 'IBM',
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: const Color(0xFFE2E8F0),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        const Text(
                                          'حجم الخط',
                                          style: TextStyle(
                                            fontFamily: 'IBM',
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF475569),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        const Text(
                                          'أ',
                                          style: TextStyle(
                                            fontFamily: 'IBM',
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                        Expanded(
                                          child: SliderTheme(
                                            data: SliderTheme.of(context).copyWith(
                                              trackHeight: 3.5,
                                              thumbShape:
                                                  const RoundSliderThumbShape(
                                                    enabledThumbRadius: 7,
                                                  ),
                                              overlayShape:
                                                  const RoundSliderOverlayShape(
                                                    overlayRadius: 14,
                                                  ),
                                              activeTrackColor:
                                                  AppColors.primary,
                                              inactiveTrackColor: const Color(
                                                0xFFE2E8F0,
                                              ),
                                              thumbColor: AppColors.primary,
                                            ),
                                            child: Slider(
                                              value: _answerFontSize,
                                              min: 12,
                                              max: 26,
                                              divisions: 7,
                                              label:
                                                  '${_answerFontSize.toInt()}',
                                              onChanged: (v) => setState(
                                                () => _answerFontSize = v,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const Text(
                                          'أ',
                                          style: TextStyle(
                                            fontFamily: 'IBM',
                                            fontSize: 18,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.primaryDark,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          '${_answerFontSize.toInt()}',
                                          style: const TextStyle(
                                            fontFamily: 'IBM',
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Directionality(
                                    textDirection:
                                        PdfAssistantChatScreen.detectTextDirection(
                                          answerText,
                                        ),
                                    child: TypewriterText(
                                      text: isLongAnswer && !_answerExpanded
                                          ? '${answerText.substring(0, 260)}...'
                                          : answerText,
                                      animate: !_answerAnimated,
                                      onCompleted: () {
                                        if (mounted) {
                                          setState(
                                            () => _answerAnimated = true,
                                          );
                                        }
                                      },
                                      style: TextStyle(
                                        fontFamily: 'IBM',
                                        fontSize: _answerFontSize,
                                        color: const Color(0xFF1E293B),
                                        height: 1.65,
                                      ),
                                    ),
                                  ),
                                  if (isUnrelatedAnswer) ...[
                                    const SizedBox(height: 12),
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFFBEB),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: AppColors.warning.withValues(
                                            alpha: 0.4,
                                          ),
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          const Text(
                                            'ربما حدث خطأ أدى لهذا، تريد المحاولة مجدداً؟',
                                            style: TextStyle(
                                              fontFamily: 'IBM',
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF92400E),
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          FilledButton.icon(
                                            onPressed: _loading
                                                ? null
                                                : _retryLastRequest,
                                            style: FilledButton.styleFrom(
                                              backgroundColor:
                                                  AppColors.primary,
                                              foregroundColor: Colors.white,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 9,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                            ),
                                            icon: const Icon(
                                              Icons.refresh_rounded,
                                              size: 17,
                                            ),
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
                                  if (isLongAnswer) ...[
                                    const SizedBox(height: 6),
                                    Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: TextButton.icon(
                                        onPressed: () => setState(
                                          () => _answerExpanded =
                                              !_answerExpanded,
                                        ),
                                        icon: Icon(
                                          _answerExpanded
                                              ? Icons.expand_less_rounded
                                              : Icons.expand_more_rounded,
                                          size: 18,
                                        ),
                                        label: Text(
                                          _answerExpanded
                                              ? 'عرض أقل'
                                              : 'عرض المزيد',
                                          style: const TextStyle(
                                            fontFamily: 'IBM',
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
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
          ),
        ),
      ),
    );
  }
}
