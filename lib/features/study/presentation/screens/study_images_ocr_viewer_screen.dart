import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../core/services/feature_quota_service.dart';
import '../../../../core/services/payment_settings_service.dart';
import '../../../../core/widgets/subscription_limit_hint.dart';
import '../../../../core/widgets/typewriter_text.dart';
import '../../../core/theme/app_colors.dart';
import '../../../lectures/presentation/widgets/pdf_viewer/pdf_editor_screen.dart';
import '../../../novels/domain/novel_entities.dart';
import '../../../novels/presentation/widgets/novel_chapter_quiz_screen.dart';
import '../../../novels/presentation/widgets/novel_subscription_sheet.dart';
import '../../../podcasts/data/services/podcast_translation_service.dart';
import '../../data/ai_assistant_service.dart';
import '../../data/mlkit_ocr_service.dart';
import '../../data/ocr_quota_service.dart';
import '../widgets/ocr_extracted_text_sheet.dart';
import '../widgets/ocr_interactive_overlay.dart';
import '../widgets/pdf_page_assistant_sheet.dart';
import '../widgets/saved_study_exams_sheet.dart';
import 'study_ambience_mixer.dart';
import 'study_camera_screen.dart';

/// Displays selected/captured study pages stacked vertically with pinch-to-zoom,
/// high-contrast OCR extraction, automatic English-to-Arabic translation,
/// hidden-WebView Gemini quick summary with persistent cache, expandable cards,
/// floating multi-page AI assistant (up to 5 pages), and fixed PDF export.
class StudyImagesOcrViewerScreen extends StatefulWidget {
  const StudyImagesOcrViewerScreen({
    super.key,
    required this.imagePaths,
    this.title = 'صفحات الدراسة',
    this.captureMode = false,
  });

  final List<String> imagePaths;
  final String title;
  final bool captureMode;

  @override
  State<StudyImagesOcrViewerScreen> createState() =>
      _StudyImagesOcrViewerScreenState();
}

class _StudyImagesOcrViewerScreenState
    extends State<StudyImagesOcrViewerScreen> {
  final OcrQuotaService _quotaService = OcrQuotaService();
  late List<String> _imagePaths;
  OcrQuotaStatus? _quota;
  FeatureQuotaSnapshot? _ocrSnapshot;
  FeatureQuotaSnapshot? _aiSnapshot;
  bool _isExtracting = false;
  bool _isSavingPdf = false;
  bool _selectionMode = false;
  int? _extractingIndex;
  final Map<int, String> _pageTexts = {};
  final Map<int, String> _pageTranslations = {};
  final Map<int, String> _pageSummaries = {};
  List<NovelChapterQuestion> _savedExamQuestions = const [];
  List<SavedStudyExam> _savedExams = [];
  final Map<int, bool> _loadingSummary = {};
  final Map<int, List<OcrWordBox>> _wordBoxes = {};
  final Map<int, Size> _imageSizes = {};
  final Set<int> _completedSummaryAnimations = {};
  final Set<int> _expandedTranslations = {};
  final Set<int> _expandedSummaries = {};
  AiAssistantService? _hiddenAiSession;
  File? _cacheFile;
  Map<String, dynamic> _diskCache = {};

  @override
  void initState() {
    super.initState();
    _imagePaths = List<String>.from(widget.imagePaths);
    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    await _loadDiskCache();
    await _loadQuotas();
    if (widget.captureMode &&
        _imagePaths.isNotEmpty &&
        !_pageTexts.containsKey(0)) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _extractAndAnalyzePage(0),
      );
    }
  }

  Future<void> _loadDiskCache() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _cacheFile = File('${dir.path}/ocr_page_cache_v1.json');
      if (await _cacheFile!.exists()) {
        final raw = await _cacheFile!.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            _diskCache = Map<String, dynamic>.from(decoded);
          }
        }
      }
      if (!mounted) return;
      for (var i = 0; i < _imagePaths.length; i++) {
        final entry = _diskCache[_imagePaths[i]];
        if (entry is Map) {
          final text = entry['text']?.toString() ?? '';
          final translation = entry['translation']?.toString() ?? '';
          final summary = entry['summary']?.toString() ?? '';
          if (text.isNotEmpty) _pageTexts[i] = text;
          if (translation.isNotEmpty) _pageTranslations[i] = translation;
          if (summary.isNotEmpty) {
            _pageSummaries[i] = summary;
            _completedSummaryAnimations.add(i);
          }
        }
      }
      final examsListKey = _examsListCacheKey();
      final rawExamsList = _diskCache[examsListKey];
      if (rawExamsList is List) {
        _savedExams = rawExamsList
            .whereType<Map>()
            .map((m) => SavedStudyExam.fromJson(Map<String, dynamic>.from(m)))
            .where((e) => e.questions.isNotEmpty)
            .toList();
      } else {
        final examKey = _examCacheKey();
        final rawExam = _diskCache[examKey];
        if (rawExam is List) {
          _savedExamQuestions = rawExam
              .whereType<Map>()
              .map(
                (m) => NovelChapterQuestion.fromMap(
                  Map<String, dynamic>.from(m),
                ),
              )
              .toList();
          if (_savedExamQuestions.isNotEmpty) {
            _savedExams = [
              SavedStudyExam(
                id: _examIdFor(_savedExamQuestions),
                title: 'امتحان ${widget.title}',
                pageNumbers: const [],
                questions: _savedExamQuestions,
                createdAt: DateTime.now(),
              ),
            ];
          }
        }
      }
      if (_savedExams.isNotEmpty && _savedExamQuestions.isEmpty) {
        _savedExamQuestions = _savedExams.first.questions;
      }
      setState(() {});
    } catch (_) {}
  }

  String _examCacheKey() => 'exam_${_imagePaths.join('|')}';
  String _examsListCacheKey() => 'exams_v2_${_imagePaths.join('|')}';

  String _examIdFor(List<NovelChapterQuestion> questions) {
    final raw = questions.map((q) => q.question).join('|');
    return 'study_exam_${md5.convert(utf8.encode(raw)).toString()}';
  }

  Future<void> _saveExamsListToCache() async {
    try {
      if (_cacheFile == null) return;
      _diskCache[_examsListCacheKey()] = [
        for (final e in _savedExams) e.toJson(),
      ];
      await _cacheFile!.writeAsString(jsonEncode(_diskCache), flush: true);
    } catch (_) {}
  }

  Future<void> _recordExamScore(String examId, int score) async {
    final idx = _savedExams.indexWhere((e) => e.id == examId);
    if (idx < 0) return;
    setState(() {
      _savedExams[idx] = _savedExams[idx].withScore(score);
    });
    await _saveExamsListToCache();
  }

  Future<void> _openSavedExams() async {
    await SavedStudyExamsSheet.show(
      context,
      documentTitle: widget.title,
      exams: _savedExams,
      onOpenExam: (exam) async {
        final chapter = NovelChapter(
          id: exam.id,
          title: exam.title,
          order: 1,
          text: _pageTexts.values.join('\n\n'),
          translation: '',
          audioUrl: '',
          questions: exam.questions,
        );
        await NovelChapterQuizScreen.open(
          context,
          novelTitle: widget.title,
          chapter: chapter,
          onCompleted: (result) async {
            await _recordExamScore(exam.id, result.correctCount);
          },
        );
      },
    );
  }

  Future<void> _savePageToCache(int index) async {
    try {
      if (_cacheFile == null || index < 0 || index >= _imagePaths.length) {
        return;
      }
      final key = _imagePaths[index];
      _diskCache[key] = {
        'text': _pageTexts[index] ?? '',
        'translation': _pageTranslations[index] ?? '',
        'summary': _pageSummaries[index] ?? '',
        'updatedAt': DateTime.now().toIso8601String(),
      };
      await _cacheFile!.writeAsString(jsonEncode(_diskCache), flush: true);
    } catch (_) {}
  }

  @override
  void dispose() {
    if (_hiddenAiSession != null) {
      unawaited(_hiddenAiSession!.close());
    }
    super.dispose();
  }

  Future<void> _loadQuotas() async {
    final status = await _quotaService.getStatus();
    final ocrSnap = await FeatureQuotaService.instance.getStatus(
      LimitedFeature.ocr,
    );
    final aiSnap = await FeatureQuotaService.instance.getStatus(
      LimitedFeature.pdfAi,
    );
    if (mounted) {
      setState(() {
        _quota = status;
        _ocrSnapshot = ocrSnap;
        _aiSnapshot = aiSnap;
      });
    }
  }

  Future<void> _storeOcrResult(int index, OcrPageResult result) async {
    final codec = await ui.instantiateImageCodec(
      await File(_imagePaths[index]).readAsBytes(),
    );
    final image = (await codec.getNextFrame()).image;
    final size = Size(image.width.toDouble(), image.height.toDouble());
    image.dispose();
    codec.dispose();
    if (mounted) {
      setState(() {
        _pageTexts[index] = result.text;
        _wordBoxes[index] = result.words;
        _imageSizes[index] = size;
      });
      await _savePageToCache(index);
    }
  }

  bool _containsEnglish(String text) => RegExp(r'[A-Za-z]{2,}').hasMatch(text);

  Future<void> _extractAndAnalyzePage(int index) async {
    if (_isExtracting) return;
    setState(() {
      _isExtracting = true;
      _extractingIndex = index;
    });

    try {
      final quotaResult = await _quotaService.consumePages(1);
      await _loadQuotas();
      if (!quotaResult.allowed) {
        if (mounted) {
          await NovelSubscriptionSheet.show(
            context,
            message:
                'انتهت الحصة المجانية لاستخراج النص (10 مرات شهريًا). اشترك لفتح عدد غير محدود.',
          );
          if (mounted) await _loadQuotas();
        }
        return;
      }

      final result = await MlkitOcrService.instance.extractPageFromImage(
        _imagePaths[index],
      );
      if (!mounted) return;
      await _storeOcrResult(index, result);

      final text = result.text.trim();
      if (text.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('لم يتم العثور على نص واضح في هذه الصفحة.'),
            ),
          );
        }
        return;
      }

      if (_containsEnglish(text)) {
        final translated = await PodcastTranslationService.instance
            .translateTextFree(text, from: 'en', to: 'ar');
        if (mounted && translated.trim().isNotEmpty) {
          setState(() => _pageTranslations[index] = translated.trim());
          await _savePageToCache(index);
        }
      }

      final aiQuota = await FeatureQuotaService.instance.consume(
        LimitedFeature.pdfAi,
      );
      if (mounted) setState(() => _aiSnapshot = aiQuota);
      if (aiQuota.allowed) {
        unawaited(_fetchQuickSummary(index, text));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر تحليل الصفحة: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isExtracting = false;
          _extractingIndex = null;
        });
      }
    }
  }

  Future<void> _fetchQuickSummary(int index, String pageText) async {
    if (!mounted) return;
    setState(() => _loadingSummary[index] = true);
    final session = AiAssistantService();
    setState(() => _hiddenAiSession = session);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final summary = await session
          .ask('لخّص هذه الصفحة في 3 نقاط واضحة ومختصرة بالعربية.', pageText)
          .timeout(const Duration(seconds: 35));
      if (mounted && summary.trim().isNotEmpty) {
        setState(() {
          _pageSummaries[index] = summary.trim();
          _completedSummaryAnimations.remove(index);
        });
        await _savePageToCache(index);
      }
    } catch (_) {
      // Keep translation visible even if hidden Gemini WebView times out.
    } finally {
      unawaited(session.close());
      if (mounted) {
        setState(() {
          _loadingSummary[index] = false;
          if (_hiddenAiSession == session) _hiddenAiSession = null;
        });
      }
    }
  }

  Future<void> _addMoreImages() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final newPaths = picked.files
          .map((f) => f.path)
          .whereType<String>()
          .where((p) => p.isNotEmpty && !_imagePaths.contains(p))
          .toList();
      if (newPaths.isNotEmpty && mounted) {
        setState(() => _imagePaths.addAll(newPaths));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر فتح الصور: $error')));
      }
    }
  }

  Future<void> _captureNextPage() async {
    if (_isExtracting) return;
    final paths = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(
        builder: (_) => const StudyCameraScreen(multiPage: true),
      ),
    );
    if (!mounted || paths == null || paths.isEmpty) return;
    setState(() {
      for (final p in paths) {
        if (!_imagePaths.contains(p)) _imagePaths.add(p);
      }
    });
  }

  Future<void> _createAndOpenPdf() async {
    if (_isSavingPdf || _imagePaths.isEmpty) return;
    setState(() => _isSavingPdf = true);
    try {
      const pageFormat = PdfPageFormat.a4;
      const pageMargin = 16.0;
      final maxImageWidth = pageFormat.width - (pageMargin * 2);
      final maxImageHeight = pageFormat.height - (pageMargin * 2);
      final document = pw.Document();
      for (var index = 0; index < _imagePaths.length; index++) {
        final bytes = await File(_imagePaths[index]).readAsBytes();
        final image = pw.MemoryImage(bytes);
        document.addPage(
          pw.Page(
            pageFormat: pageFormat,
            margin: const pw.EdgeInsets.all(pageMargin),
            build: (_) => pw.Center(
              child: pw.Image(
                image,
                fit: pw.BoxFit.contain,
                width: maxImageWidth,
                height: maxImageHeight,
              ),
            ),
          ),
        );
      }
      final directory = await getApplicationSupportDirectory();
      final target = File(
        '${directory.path}/study_capture_${DateTime.now().millisecondsSinceEpoch}.pdf',
      );
      await target.writeAsBytes(await document.save(), flush: true);

      // Save combined summaries alongside the PDF so they persist with it
      final combinedSummary = [
        for (var i = 0; i < _imagePaths.length; i++)
          if ((_pageSummaries[i]?.trim().isNotEmpty ?? false))
            'صفحة ${i + 1}:\n${_pageSummaries[i]!.trim()}',
      ].join('\n\n');
      if (_pageTexts.isNotEmpty) {
        await File('${target.path}.ocr.json').writeAsString(
          jsonEncode({
            for (final entry in _pageTexts.entries)
              entry.key.toString(): entry.value,
          }),
          flush: true,
        );
      }
      if (combinedSummary.isNotEmpty) {
        await File('${target.path}.summary.txt').writeAsString(
          combinedSummary,
          flush: true,
        );
      }
      if (_savedExamQuestions.isNotEmpty) {
        await File('${target.path}.exam.json').writeAsString(
          jsonEncode([
            for (final q in _savedExamQuestions)
              {
                'id': q.id,
                'chapter_id': q.chapterId,
                'question': q.question,
                'options': q.options,
                'correct_index': q.correctIndex,
                'explanation': q.explanation,
                'sort_order': q.sortOrder,
              },
          ]),
          flush: true,
        );
      }

      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => PdfEditorScreen(
            pdfUrl: Uri.file(target.path).toString(),
            title: '${widget.title} (${_imagePaths.length} صفحات)',
            enableAmbientSounds: true,
            preventScreenshots: false,
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر إنشاء PDF: $error')));
      }
    } finally {
      if (mounted) setState(() => _isSavingPdf = false);
    }
  }

  Future<void> _openFloatingAiAssistant({int? initialPageIndex}) async {
    if (_pageTexts.isEmpty) {
      // Extract up to first 5 pages automatically if none extracted yet
      final count = _imagePaths.length.clamp(0, 5);
      for (var i = 0; i < count; i++) {
        if (!_pageTexts.containsKey(i)) {
          final res = await MlkitOcrService.instance.extractPageFromImage(
            _imagePaths[i],
          );
          if (!mounted) return;
          if (res.text.trim().isNotEmpty) {
            await _storeOcrResult(i, res);
          }
        }
      }
    }

    if (!mounted) return;
    if (_pageTexts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('اضغط على استخراج النص في أي صفحة أولًا لتشغيل المساعد.'),
        ),
      );
      return;
    }

    final initialText = initialPageIndex != null
        ? (_pageTexts[initialPageIndex] ?? '')
        : _pageTexts.values.first;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PdfPageAssistantSheet(
        pageText: initialText,
        pagesTexts: Map<int, String>.from(_pageTexts),
        imagePaths: _imagePaths,
        totalPages: _imagePaths.length,
        cacheKey: _imagePaths.join('|'),
        onExtractPageText: (pageIdx) async {
          if (pageIdx < 0 || pageIdx >= _imagePaths.length) return '';
          if (_pageTexts[pageIdx]?.trim().isNotEmpty == true) {
            return _pageTexts[pageIdx]!;
          }
          final res = await MlkitOcrService.instance.extractPageFromImage(
            _imagePaths[pageIdx],
          );
          if (res.text.trim().isNotEmpty) {
            await _storeOcrResult(pageIdx, res);
          }
          return res.text;
        },
        documentTitle: widget.title,
        savedExamQuestions: _savedExamQuestions,
        onSaveSummary: (pageIndices, summary) async {
          for (final idx in pageIndices) {
            if (mounted) {
              setState(() {
                _pageSummaries[idx] = summary;
                _completedSummaryAnimations.add(idx);
              });
            }
            await _savePageToCache(idx);
          }
        },
        onSaveExam: (pageIndices, questions) async {
          final examId = _examIdFor(questions);
          final pages = pageIndices.map((i) => i + 1).toList()..sort();
          final title = pages.isEmpty
              ? 'امتحان ${widget.title}'
              : 'امتحان صفحات ${pages.join('، ')}';
          final newExam = SavedStudyExam(
            id: examId,
            title: title,
            pageNumbers: pages,
            questions: questions,
            createdAt: DateTime.now(),
          );
          if (mounted) {
            setState(() {
              _savedExamQuestions = questions;
              _savedExams.removeWhere((e) => e.id == examId);
              _savedExams.insert(0, newExam);
            });
          }
          await _saveExamsListToCache();
        },
        onExamCompleted: (examId, correctCount, totalCount) async {
          await _recordExamScore(examId, correctCount);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final quotaLabel = !PaymentSettingsService.instance.isEnabled
        ? ''
        : _quota == null
        ? ''
        : (_quota!.unlimited
              ? 'اشتراك نشط • بلا حدود'
              : 'المتبقي: ${_quota!.remaining ?? 0}/${_quota!.dailyLimit ?? 10}');

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF1F5F9),
        floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _isExtracting ? null : () => _openFloatingAiAssistant(),
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.auto_awesome_rounded, size: 20),
          label: const Text(
            'مساعدة الذكاء الاصطناعي',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        appBar: AppBar(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF0F172A),
          elevation: 0,
          surfaceTintColor: Colors.white,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${widget.title} (${_imagePaths.length})',
                style: const TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (quotaLabel.isNotEmpty)
                Text(
                  quotaLabel,
                  style: const TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
            ],
          ),
          actions: [
            if (widget.captureMode)
              IconButton(
                tooltip: 'تصوير صفحات إضافية',
                onPressed: _isExtracting ? null : _captureNextPage,
                icon: const Icon(
                  Icons.camera_alt_outlined,
                  color: AppColors.primary,
                ),
              ),
            IconButton(
              tooltip: 'الامتحانات المحفوظة',
              onPressed: _openSavedExams,
              icon: const Icon(
                Icons.quiz_outlined,
                color: AppColors.primary,
              ),
            ),
            IconButton(
              tooltip: 'إضافة صور',
              onPressed: _addMoreImages,
              icon: const Icon(
                Icons.add_photo_alternate_outlined,
                color: AppColors.primary,
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: FilledButton.icon(
                onPressed: _isSavingPdf ? null : _createAndOpenPdf,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: _isSavingPdf
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.picture_as_pdf_rounded, size: 16),
                label: const Text(
                  'حفظ PDF',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (_hiddenAiSession != null)
              Positioned(
                width: 1,
                height: 1,
                child: Opacity(
                  opacity: 0,
                  child: WebViewWidget(controller: _hiddenAiSession!.controller),
                ),
              ),
            Column(
              children: [
                if (_ocrSnapshot != null && !_ocrSnapshot!.hasSubscription)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                    child: SubscriptionLimitHint(
                      snapshot: _ocrSnapshot,
                      onSubscribed: _loadQuotas,
                    ),
                  ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                    itemCount: _imagePaths.length,
                    itemBuilder: (context, index) => _buildPageCard(index),
                  ),
                ),
              ],
            ),
            const StudyAmbienceMixer(),
          ],
        ),
      ),
    );
  }

  Widget _buildPageCard(int index) {
    final path = _imagePaths[index];
    final cacheWidth =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context) *
                2)
            .round();
    final isThisExtracting = _isExtracting && _extractingIndex == index;
    final hasExtracted = (_pageTexts[index]?.trim().isNotEmpty ?? false);
    final translation = _pageTranslations[index];
    final summary = _pageSummaries[index];
    final loadingSummary = _loadingSummary[index] == true;
    final isTranslationExpanded = _expandedTranslations.contains(index);
    final isSummaryExpanded = _expandedSummaries.contains(index);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clean high-contrast page header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
              border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'صفحة ${index + 1} من ${_imagePaths.length}',
                    style: const TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!hasExtracted)
                            FilledButton.icon(
                    onPressed: _isExtracting
                        ? null
                        : () => _extractAndAnalyzePage(index),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.primary.withValues(
                        alpha: 0.5,
                      ),
                      disabledForegroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: isThisExtracting
                        ? const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.document_scanner_rounded, size: 15),
                    label: Text(
                      isThisExtracting
                          ? 'جاري التحليل...'
                          : 'استخراج وترجمة وتلخيص',
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  )
                else ...[
                  IconButton(
                    tooltip: 'عرض النص المستخرج',
                    onPressed: () => OcrExtractedTextSheet.show(
                      context,
                      title: '${widget.title} - صفحة ${index + 1}',
                      extractedText: _pageTexts[index] ?? '',
                    ),
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.all(6),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.article_outlined,
                      size: 18,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  FilterChip(
                    selected: _selectionMode,
                    onSelected: (v) => setState(() => _selectionMode = v),
                    showCheckmark: false,
                    backgroundColor: const Color(0xFFF1F5F9),
                    selectedColor: AppColors.primary,
                    side: BorderSide(
                      color: _selectionMode
                          ? AppColors.primary
                          : const Color(0xFFCBD5E1),
                    ),
                    label: Text(
                      'تحديد جملة',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: _selectionMode
                            ? Colors.white
                            : const Color(0xFF334155),
                      ),
                    ),
                    avatar: Icon(
                      Icons.select_all_rounded,
                      size: 14,
                      color: _selectionMode ? Colors.white : AppColors.primary,
                    ),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: const Color(0xFF10B981).withValues(alpha: 0.3),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.check_circle_rounded,
                          size: 14,
                          color: Color(0xFF059669),
                        ),
                        SizedBox(width: 4),
                        Text(
                          'تم التحليل',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF059669),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Zoomable image with tappable OCR word overlays (draggable/resizable word card)
          ClipRRect(
            borderRadius:
                (translation == null && summary == null && !loadingSummary)
                ? const BorderRadius.vertical(bottom: Radius.circular(18))
                : BorderRadius.zero,
            child: InteractiveViewer(
              minScale: 1.0,
              maxScale: 4.0,
              child: _imageSizes[index] == null
                  ? Image.file(
                      File(path),
                      fit: BoxFit.fitWidth,
                      cacheWidth: cacheWidth,
                    )
                  : Builder(
                      builder: (context) {
                        final original = _imageSizes[index]!;
                        final width = MediaQuery.sizeOf(context).width - 26;
                        final scale = width / original.width;
                        return SizedBox(
                          width: width,
                          height: original.height * scale,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: Image.file(
                                  File(path),
                                  fit: BoxFit.fill,
                                  cacheWidth: cacheWidth,
                                ),
                              ),
                              Positioned.fill(
                                child: OcrInteractiveOverlay(
                                  words: _wordBoxes[index] ?? const [],
                                  scaleX: scale,
                                  scaleY: scale,
                                  documentTitle: widget.title,
                                  fillBackground: false,
                                  selectionMode: _selectionMode,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ),

          // Expandable / Collapsible Translation Card
          if (translation != null && translation.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    onTap: () => setState(() {
                      if (isTranslationExpanded) {
                        _expandedTranslations.remove(index);
                      } else {
                        _expandedTranslations.add(index);
                      }
                    }),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.translate_rounded,
                          size: 16,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'ترجمة الصفحة',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          isTranslationExpanded ? 'إخفاء' : 'تمديد',
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                        Icon(
                          isTranslationExpanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    translation,
                    maxLines: isTranslationExpanded ? null : 4,
                    overflow: isTranslationExpanded
                        ? TextOverflow.visible
                        : TextOverflow.ellipsis,
                    textDirection: TextDirection.rtl,
                    style: const TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 13,
                      color: Color(0xFF1E293B),
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),

          // Expandable / Collapsible Quick AI Summary Card (no animation restart on scroll)
          if (loadingSummary || (summary != null && summary.isNotEmpty))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_aiSnapshot != null && !_aiSnapshot!.hasSubscription) ...[
                    SubscriptionLimitHint(
                      snapshot: _aiSnapshot,
                      compact: true,
                      onSubscribed: _loadQuotas,
                    ),
                    const SizedBox(height: 6),
                  ],
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFF10B981).withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          onTap: summary == null
                              ? null
                              : () => setState(() {
                                  if (isSummaryExpanded) {
                                    _expandedSummaries.remove(index);
                                  } else {
                                    _expandedSummaries.add(index);
                                  }
                                }),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.auto_awesome_rounded,
                                size: 16,
                                color: Color(0xFF047857),
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                'ملخص سريع للصفحة',
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF047857),
                                ),
                              ),
                              const Spacer(),
                              if (summary != null) ...[
                                Text(
                                  isSummaryExpanded ? 'إخفاء' : 'تمديد',
                                  style: const TextStyle(
                                    fontFamily: 'IBM',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF047857),
                                  ),
                                ),
                                Icon(
                                  isSummaryExpanded
                                      ? Icons.expand_less_rounded
                                      : Icons.expand_more_rounded,
                                  size: 18,
                                  color: const Color(0xFF047857),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (loadingSummary)
                          const Row(
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF047857),
                                ),
                              ),
                              SizedBox(width: 8),
                              Text(
                                'جاري إعداد الملخص السريع...',
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  fontSize: 12,
                                  color: Color(0xFF475569),
                                ),
                              ),
                            ],
                          )
                        else if (!isSummaryExpanded &&
                            summary!.length > 220 &&
                            _completedSummaryAnimations.contains(index))
                          Text(
                            '${summary.substring(0, 220)}...',
                            textDirection: TextDirection.rtl,
                            style: const TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF065F46),
                              height: 1.6,
                            ),
                          )
                        else
                          TypewriterText(
                            text: summary!,
                            animate: !_completedSummaryAnimations.contains(index),
                            onCompleted: () {
                              if (mounted) {
                                setState(
                                  () => _completedSummaryAnimations.add(index),
                                );
                              }
                            },
                            style: const TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF065F46),
                              height: 1.6,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
