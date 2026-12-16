import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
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
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _pageKeys = {};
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
  Future<void> _cacheWrite = Future.value();

  @override
  void initState() {
    super.initState();
    _imagePaths = List<String>.from(widget.imagePaths);
    _initAndLoad();
  }

  GlobalKey _keyForPage(int index) =>
      _pageKeys.putIfAbsent(index, () => GlobalKey());

  void _scrollToPage(int index) {
    HapticFeedback.selectionClick();
    final ctx = _pageKeys[index]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
        alignment: 0.04,
      );
      return;
    }
    if (_scrollController.hasClients) {
      final estimatedOffset = (index * 460.0).clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );
      _scrollController.animateTo(
        estimatedOffset,
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
      );
    }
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
          final rawSize = entry['imageSize'];
          final rawWords = entry['words'];
          if (rawSize is List &&
              rawSize.length == 2 &&
              rawSize[0] is num &&
              rawSize[1] is num &&
              (rawSize[0] as num) > 0 &&
              (rawSize[1] as num) > 0 &&
              rawWords is List) {
            _imageSizes[i] = Size(
              (rawSize[0] as num).toDouble(),
              (rawSize[1] as num).toDouble(),
            );
            _wordBoxes[i] = [
              for (final rawWord in rawWords)
                if (rawWord is Map &&
                    rawWord['text'] is String &&
                    rawWord['bounds'] is List &&
                    (rawWord['bounds'] as List).length == 4 &&
                    (rawWord['bounds'] as List).every((v) => v is num))
                  OcrWordBox(
                    rawWord['text'] as String,
                    Rect.fromLTRB(
                      ((rawWord['bounds'] as List)[0] as num).toDouble(),
                      ((rawWord['bounds'] as List)[1] as num).toDouble(),
                      ((rawWord['bounds'] as List)[2] as num).toDouble(),
                      ((rawWord['bounds'] as List)[3] as num).toDouble(),
                    ),
                  ),
            ];
          }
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
                (m) =>
                    NovelChapterQuestion.fromMap(Map<String, dynamic>.from(m)),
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
      // Older cache entries saved the text but omitted its tappable word boxes.
      unawaited(_restoreLegacyWordBoxes());
    } catch (_) {}
  }

  Future<void> _restoreLegacyWordBoxes() async {
    for (var index = 0; index < _imagePaths.length; index++) {
      if (!mounted) return;
      if (!_pageTexts.containsKey(index) || _wordBoxes.containsKey(index)) {
        continue;
      }
      try {
        final path = _imagePaths[index];
        final result = await MlkitOcrService.instance.extractPageFromImage(
          path,
        );
        if (!mounted || _imagePaths[index] != path) return;
        final codec = await ui.instantiateImageCodec(
          await File(path).readAsBytes(),
        );
        final image = (await codec.getNextFrame()).image;
        final size = Size(image.width.toDouble(), image.height.toDouble());
        image.dispose();
        codec.dispose();
        if (!mounted) return;
        setState(() {
          _wordBoxes[index] = result.words;
          _imageSizes[index] = size;
        });
        await _savePageToCache(index);
      } catch (_) {
        // The extracted text remains available even if the image cannot be read.
      }
    }
  }

  String _examCacheKey() => 'exam_${_imagePaths.join('|')}';
  String _examsListCacheKey() => 'exams_v2_${_imagePaths.join('|')}';

  Future<void> _writeDiskCache() {
    final file = _cacheFile;
    if (file == null) return Future.value();
    _cacheWrite = _cacheWrite
        .catchError((_) {})
        .then((_) => file.writeAsString(jsonEncode(_diskCache), flush: true));
    return _cacheWrite;
  }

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
      await _writeDiskCache();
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
        if (_imageSizes[index] case final size?)
          'imageSize': [size.width, size.height],
        if (_wordBoxes[index] case final words?)
          'words': [
            for (final word in words)
              {
                'text': word.text,
                'bounds': [
                  word.bounds.left,
                  word.bounds.top,
                  word.bounds.right,
                  word.bounds.bottom,
                ],
              },
          ],
        'updatedAt': DateTime.now().toIso8601String(),
      };
      await _writeDiskCache();
    } catch (_) {}
  }

  @override
  void dispose() {
    _scrollController.dispose();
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
    HapticFeedback.lightImpact();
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

  void _showAddPagesSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.black12,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'إضافة صفحات جديدة',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  tileColor: const Color(0xFFF8FAFC),
                  leading: Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.camera_alt_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                  title: const Text(
                    'التقاط صفحات بالكاميرا',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: const Text(
                    'تصوير صفحة أو عدة صفحات متتالية',
                    style: TextStyle(fontFamily: 'IBM', fontSize: 11.5),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _captureNextPage();
                  },
                ),
                const SizedBox(height: 8),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  tileColor: const Color(0xFFF8FAFC),
                  leading: Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: const Color(0xFF059669).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.add_photo_alternate_rounded,
                      color: Color(0xFF059669),
                      size: 20,
                    ),
                  ),
                  title: const Text(
                    'اختيار صور من المعرض',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: const Text(
                    'إضافة صورة أو أكثر من جهازك',
                    style: TextStyle(fontFamily: 'IBM', fontSize: 11.5),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _addMoreImages();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
        final ocrExport = <String, dynamic>{};
        for (final entry in _pageTexts.entries) {
          final pageIndex = entry.key;
          final pageNumKey = (pageIndex + 1).toString();
          final imgSize = _imageSizes[pageIndex];
          final rawWords = _wordBoxes[pageIndex] ?? const <OcrWordBox>[];

          double exportW = pageFormat.width;
          double exportH = pageFormat.height;
          final mappedWords = <Map<String, dynamic>>[];

          if (imgSize != null && imgSize.width > 0 && imgSize.height > 0) {
            final fitScale = math.min(
              maxImageWidth / imgSize.width,
              maxImageHeight / imgSize.height,
            );
            final drawnW = imgSize.width * fitScale;
            final drawnH = imgSize.height * fitScale;
            final offsetX = pageMargin + (maxImageWidth - drawnW) / 2;
            final offsetY = pageMargin + (maxImageHeight - drawnH) / 2;

            for (final w in rawWords) {
              mappedWords.add({
                't': w.text,
                'l': offsetX + (w.bounds.left * fitScale),
                'top': offsetY + (w.bounds.top * fitScale),
                'w': w.bounds.width * fitScale,
                'h': w.bounds.height * fitScale,
              });
            }
          }

          ocrExport[pageNumKey] = {
            'text': entry.value,
            'width': exportW,
            'height': exportH,
            'words': mappedWords,
          };
        }
        await File(
          '${target.path}.ocr.json',
        ).writeAsString(jsonEncode(ocrExport), flush: true);
      }
      if (combinedSummary.isNotEmpty) {
        await File(
          '${target.path}.summary.txt',
        ).writeAsString(combinedSummary, flush: true);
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
          content: Text(
            'اضغط على استخراج النص في أي صفحة أولًا لتشغيل المساعد.',
          ),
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

    final mq = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (mq.width * dpr * 1.25).round();
    final imageDisplayWidth = mq.width - 26;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF1F5F9),
        floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _isExtracting ? null : () => _openFloatingAiAssistant(),
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          elevation: 3,
          icon: const Icon(Icons.auto_awesome_rounded, size: 19),
          label: const Text(
            'مساعدة الذكاء الاصطناعي',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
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
                  child: WebViewWidget(
                    controller: _hiddenAiSession!.controller,
                  ),
                ),
              ),
            Scrollbar(
              controller: _scrollController,
              radius: const Radius.circular(4),
              child: CustomScrollView(
                controller: _scrollController,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                cacheExtent: 900,
                slivers: [
                  SliverAppBar(
                    pinned: true,
                    floating: true,
                    snap: true,
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF0F172A),
                    surfaceTintColor: Colors.white,
                    elevation: 0,
                    scrolledUnderElevation: 1,
                    bottom: const PreferredSize(
                      preferredSize: Size.fromHeight(1),
                      child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                    ),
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
                      _AppBarActionIcon(
                        icon: Icons.quiz_outlined,
                        tooltip: 'الامتحانات المحفوظة',
                        showDot: _savedExams.isNotEmpty,
                        onPressed: _openSavedExams,
                      ),
                      const SizedBox(width: 6),
                      _AppBarActionIcon(
                        icon: Icons.add_circle_outline_rounded,
                        tooltip: 'إضافة صفحات',
                        onPressed: _isExtracting ? null : _showAddPagesSheet,
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 12),
                        child: FilledButton.icon(
                          onPressed: _isSavingPdf ? null : _createAndOpenPdf,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
                              : const Icon(
                                  Icons.picture_as_pdf_rounded,
                                  size: 16,
                                ),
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

                  if (_ocrSnapshot != null && !_ocrSnapshot!.hasSubscription)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                        child: SubscriptionLimitHint(
                          snapshot: _ocrSnapshot,
                          onSubscribed: _loadQuotas,
                        ),
                      ),
                    ),

                  // Quick-jump page strip for multi-page sessions
                  if (_imagePaths.length > 1)
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 46,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                          itemCount: _imagePaths.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            final extracted =
                                (_pageTexts[index]?.trim().isNotEmpty ?? false);
                            final extracting =
                                _isExtracting && _extractingIndex == index;
                            return _PageJumpPill(
                              pageNumber: index + 1,
                              extracted: extracted,
                              extracting: extracting,
                              onTap: () => _scrollToPage(index),
                            );
                          },
                        ),
                      ),
                    ),

                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
                    sliver: SliverList.builder(
                      itemCount: _imagePaths.length,
                      itemBuilder: (context, index) => RepaintBoundary(
                        key: _keyForPage(index),
                        child: _StudyPageCard(
                          index: index,
                          totalPages: _imagePaths.length,
                          path: _imagePaths[index],
                          documentTitle: widget.title,
                          cacheWidth: cacheWidth,
                          imageDisplayWidth: imageDisplayWidth,
                          imageSize: _imageSizes[index],
                          wordBoxes: _wordBoxes[index] ?? const [],
                          extractedText: _pageTexts[index],
                          translation: _pageTranslations[index],
                          summary: _pageSummaries[index],
                          isExtracting: _isExtracting,
                          isThisExtracting:
                              _isExtracting && _extractingIndex == index,
                          loadingSummary: _loadingSummary[index] == true,
                          selectionMode: _selectionMode,
                          isTranslationExpanded: _expandedTranslations.contains(
                            index,
                          ),
                          isSummaryExpanded: _expandedSummaries.contains(index),
                          summaryAnimationCompleted: _completedSummaryAnimations
                              .contains(index),
                          aiSnapshot: _aiSnapshot,
                          onSubscribed: _loadQuotas,
                          onExtract: () => _extractAndAnalyzePage(index),
                          onToggleSelectionMode: () {
                            HapticFeedback.selectionClick();
                            setState(() => _selectionMode = !_selectionMode);
                          },
                          onOpenExtractedText: () => OcrExtractedTextSheet.show(
                            context,
                            title: '${widget.title} - صفحة ${index + 1}',
                            extractedText: _pageTexts[index] ?? '',
                          ),
                          onOpenPageAi: () =>
                              _openFloatingAiAssistant(initialPageIndex: index),
                          onToggleTranslation: () => setState(() {
                            if (_expandedTranslations.contains(index)) {
                              _expandedTranslations.remove(index);
                            } else {
                              _expandedTranslations.add(index);
                            }
                          }),
                          onToggleSummary: () => setState(() {
                            if (_expandedSummaries.contains(index)) {
                              _expandedSummaries.remove(index);
                            } else {
                              _expandedSummaries.add(index);
                            }
                          }),
                          onSummaryAnimationCompleted: () {
                            if (mounted) {
                              setState(
                                () => _completedSummaryAnimations.add(index),
                              );
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const StudyAmbienceMixer(),
          ],
        ),
      ),
    );
  }
}

class _AppBarActionIcon extends StatelessWidget {
  const _AppBarActionIcon({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.showDot = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: SizedBox(
                width: 36,
                height: 36,
                child: Icon(
                  icon,
                  size: 19,
                  color: onPressed == null
                      ? AppColors.primary.withValues(alpha: 0.4)
                      : AppColors.primary,
                ),
              ),
            ),
          ),
          if (showDot)
            Positioned(
              top: -2,
              right: -2,
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: const Color(0xFF059669),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PageJumpPill extends StatelessWidget {
  const _PageJumpPill({
    required this.pageNumber,
    required this.extracted,
    required this.extracting,
    required this.onTap,
  });

  final int pageNumber;
  final bool extracted;
  final bool extracting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dotColor = extracting
        ? AppColors.primary
        : extracted
        ? const Color(0xFF10B981)
        : const Color(0xFF94A3B8);

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: extracted
                  ? const Color(0xFF10B981).withValues(alpha: 0.45)
                  : const Color(0xFFE2E8F0),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'صفحة $pageNumber',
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
    );
  }
}

class _StudyPageCard extends StatefulWidget {
  const _StudyPageCard({
    required this.index,
    required this.totalPages,
    required this.path,
    required this.documentTitle,
    required this.cacheWidth,
    required this.imageDisplayWidth,
    required this.imageSize,
    required this.wordBoxes,
    required this.extractedText,
    required this.translation,
    required this.summary,
    required this.isExtracting,
    required this.isThisExtracting,
    required this.loadingSummary,
    required this.selectionMode,
    required this.isTranslationExpanded,
    required this.isSummaryExpanded,
    required this.summaryAnimationCompleted,
    required this.aiSnapshot,
    required this.onSubscribed,
    required this.onExtract,
    required this.onToggleSelectionMode,
    required this.onOpenExtractedText,
    required this.onOpenPageAi,
    required this.onToggleTranslation,
    required this.onToggleSummary,
    required this.onSummaryAnimationCompleted,
  });

  final int index;
  final int totalPages;
  final String path;
  final String documentTitle;
  final int cacheWidth;
  final double imageDisplayWidth;
  final Size? imageSize;
  final List<OcrWordBox> wordBoxes;
  final String? extractedText;
  final String? translation;
  final String? summary;
  final bool isExtracting;
  final bool isThisExtracting;
  final bool loadingSummary;
  final bool selectionMode;
  final bool isTranslationExpanded;
  final bool isSummaryExpanded;
  final bool summaryAnimationCompleted;
  final FeatureQuotaSnapshot? aiSnapshot;
  final VoidCallback onSubscribed;
  final VoidCallback onExtract;
  final VoidCallback onToggleSelectionMode;
  final VoidCallback onOpenExtractedText;
  final VoidCallback onOpenPageAi;
  final VoidCallback onToggleTranslation;
  final VoidCallback onToggleSummary;
  final VoidCallback onSummaryAnimationCompleted;

  @override
  State<_StudyPageCard> createState() => _StudyPageCardState();
}

class _StudyPageCardState extends State<_StudyPageCard>
    with SingleTickerProviderStateMixin {
  final TransformationController _transformController =
      TransformationController();
  final ValueNotifier<bool> _isZoomed = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _isMultiTouch = ValueNotifier<bool>(false);
  late final AnimationController _zoomAnimController;
  Animation<Matrix4>? _zoomAnimation;
  int _activePointers = 0;
  TapDownDetails? _doubleTapDetails;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_onTransformChanged);
    _zoomAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        if (_zoomAnimation != null) {
          _transformController.value = _zoomAnimation!.value;
        }
      });
  }

  void _onTransformChanged() {
    final scale = _transformController.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.03;
    if (zoomed != _isZoomed.value) {
      _isZoomed.value = zoomed;
    }
  }

  void _animateToMatrix(Matrix4 target) {
    _zoomAnimation = Matrix4Tween(
      begin: _transformController.value,
      end: target,
    ).animate(
      CurvedAnimation(parent: _zoomAnimController, curve: Curves.easeOutCubic),
    );
    _zoomAnimController.forward(from: 0);
  }

  void _handleDoubleTap() {
    HapticFeedback.selectionClick();
    if (_isZoomed.value) {
      _animateToMatrix(Matrix4.identity());
      return;
    }
    final pos = _doubleTapDetails?.localPosition ?? Offset.zero;
    const zoomScale = 2.25;
    final dx = -pos.dx * (zoomScale - 1);
    final dy = -pos.dy * (zoomScale - 1);
    final target = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(zoomScale, zoomScale, 1, 1);
    _animateToMatrix(target);
  }

  void _resetZoom() {
    HapticFeedback.selectionClick();
    _animateToMatrix(Matrix4.identity());
  }

  @override
  void dispose() {
    _zoomAnimController.dispose();
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    _isZoomed.dispose();
    _isMultiTouch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasExtracted = (widget.extractedText?.trim().isNotEmpty ?? false);
    final translation = widget.translation;
    final summary = widget.summary;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clean, uncluttered page header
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
                    'صفحة ${widget.index + 1} من ${widget.totalPages}',
                    style: const TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                ),
                const Spacer(),
                _StatusBadge(
                  hasExtracted: hasExtracted,
                  isExtracting: widget.isThisExtracting,
                ),
              ],
            ),
          ),

          // Zoomable image with effortless pinch-to-zoom, double-tap zoom, and 120fps scroll
          Listener(
            onPointerDown: (_) {
              _activePointers++;
              if (_activePointers >= 2 && !_isMultiTouch.value) {
                _isMultiTouch.value = true;
              }
            },
            onPointerUp: (_) {
              _activePointers = (_activePointers - 1).clamp(0, 10);
              if (_activePointers < 2 && _isMultiTouch.value) {
                _isMultiTouch.value = false;
              }
            },
            onPointerCancel: (_) {
              _activePointers = (_activePointers - 1).clamp(0, 10);
              if (_activePointers < 2 && _isMultiTouch.value) {
                _isMultiTouch.value = false;
              }
            },
            child: GestureDetector(
              onDoubleTapDown: (d) => _doubleTapDetails = d,
              onDoubleTap: _handleDoubleTap,
              child: Stack(
                children: [
                  AnimatedBuilder(
                    animation: Listenable.merge([_isZoomed, _isMultiTouch]),
                    builder: (context, child) => InteractiveViewer(
                      transformationController: _transformController,
                      panEnabled: _isZoomed.value || _isMultiTouch.value,
                      scaleEnabled: true,
                      minScale: 1.0,
                      maxScale: 5.0,
                      child: child!,
                    ),
                    child: widget.imageSize == null
                        ? Image.file(
                            File(widget.path),
                            fit: BoxFit.fitWidth,
                            cacheWidth: widget.cacheWidth,
                            filterQuality: FilterQuality.medium,
                            gaplessPlayback: true,
                          )
                        : Builder(
                            builder: (context) {
                              final original = widget.imageSize!;
                              final width = widget.imageDisplayWidth;
                              final scale = width / original.width;
                              return SizedBox(
                                width: width,
                                height: original.height * scale,
                                child: Stack(
                                  children: [
                                    Positioned.fill(
                                      child: Image.file(
                                        File(widget.path),
                                        fit: BoxFit.fill,
                                        cacheWidth: widget.cacheWidth,
                                        filterQuality: FilterQuality.medium,
                                        gaplessPlayback: true,
                                      ),
                                    ),
                                    Positioned.fill(
                                      child: ValueListenableBuilder<bool>(
                                        valueListenable: _isMultiTouch,
                                        builder: (context, multiTouch, overlay) =>
                                            IgnorePointer(
                                          ignoring: multiTouch,
                                          child: overlay,
                                        ),
                                        child: OcrInteractiveOverlay(
                                          words: widget.wordBoxes,
                                          scaleX: scale,
                                          scaleY: scale,
                                          documentTitle: widget.documentTitle,
                                          fillBackground: false,
                                          selectionMode: widget.selectionMode,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: _isZoomed,
                    builder: (context, zoomed, _) {
                      if (!zoomed) return const SizedBox.shrink();
                      return Positioned(
                        top: 10,
                        left: 10,
                        child: Material(
                          color: const Color(0xCC0F172A),
                          borderRadius: BorderRadius.circular(18),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: _resetZoom,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.zoom_out_map_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'إعادة الضبط',
                                    style: TextStyle(
                                      fontFamily: 'IBM',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          // Dedicated, balanced action bar below the image
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              border: const Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              borderRadius:
                  (translation == null &&
                      summary == null &&
                      !widget.loadingSummary)
                  ? const BorderRadius.vertical(bottom: Radius.circular(18))
                  : BorderRadius.zero,
            ),
            child: !hasExtracted
                ? FilledButton.icon(
                    onPressed: widget.isExtracting ? null : widget.onExtract,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.primary.withValues(
                        alpha: 0.55,
                      ),
                      disabledForegroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: widget.isThisExtracting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.document_scanner_rounded, size: 18),
                    label: Text(
                      widget.isThisExtracting
                          ? 'جاري استخراج النص والتحليل...'
                          : 'استخراج النص والترجمة والتلخيص',
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                : Row(
                    children: [
                      Expanded(
                        child: _PageActionTile(
                          icon: Icons.article_outlined,
                          label: 'النص المستخرج',
                          onTap: widget.onOpenExtractedText,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _PageActionTile(
                          icon: Icons.select_all_rounded,
                          label: 'تحديد جملة',
                          active: widget.selectionMode,
                          onTap: widget.onToggleSelectionMode,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _PageActionTile(
                          icon: Icons.auto_awesome_rounded,
                          label: 'اسأل AI',
                          onTap: widget.onOpenPageAi,
                        ),
                      ),
                    ],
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
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: widget.onToggleTranslation,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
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
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primary,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  widget.isTranslationExpanded
                                      ? 'إخفاء'
                                      : 'تمديد',
                                  style: const TextStyle(
                                    fontFamily: 'IBM',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                                Icon(
                                  widget.isTranslationExpanded
                                      ? Icons.expand_less_rounded
                                      : Icons.expand_more_rounded,
                                  size: 18,
                                  color: AppColors.primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _CopyMiniButton(
                        text: translation,
                        successMessage: 'تم نسخ الترجمة',
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: Text(
                      translation,
                      maxLines: widget.isTranslationExpanded ? null : 4,
                      overflow: widget.isTranslationExpanded
                          ? TextOverflow.visible
                          : TextOverflow.ellipsis,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 13,
                        color: Color(0xFF1E293B),
                        height: 1.65,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Expandable / Collapsible Quick AI Summary Card
          if (widget.loadingSummary || (summary != null && summary.isNotEmpty))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.aiSnapshot != null &&
                      !widget.aiSnapshot!.hasSubscription) ...[
                    SubscriptionLimitHint(
                      snapshot: widget.aiSnapshot,
                      compact: true,
                      onSubscribed: widget.onSubscribed,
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
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: summary == null
                                    ? null
                                    : widget.onToggleSummary,
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                  ),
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
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF047857),
                                        ),
                                      ),
                                      const Spacer(),
                                      if (summary != null) ...[
                                        Text(
                                          widget.isSummaryExpanded
                                              ? 'إخفاء'
                                              : 'تمديد',
                                          style: const TextStyle(
                                            fontFamily: 'IBM',
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF047857),
                                          ),
                                        ),
                                        Icon(
                                          widget.isSummaryExpanded
                                              ? Icons.expand_less_rounded
                                              : Icons.expand_more_rounded,
                                          size: 18,
                                          color: const Color(0xFF047857),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (summary != null && summary.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              _CopyMiniButton(
                                text: summary,
                                successMessage: 'تم نسخ الملخص',
                                color: const Color(0xFF047857),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),
                        if (widget.loadingSummary)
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
                        else
                          AnimatedSize(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child:
                                (!widget.isSummaryExpanded &&
                                    summary!.length > 220 &&
                                    widget.summaryAnimationCompleted)
                                ? Text(
                                    '${summary.substring(0, 220)}...',
                                    textDirection: TextDirection.rtl,
                                    style: const TextStyle(
                                      fontFamily: 'IBM',
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF065F46),
                                      height: 1.65,
                                    ),
                                  )
                                : TypewriterText(
                                    text: summary!,
                                    animate: !widget.summaryAnimationCompleted,
                                    onCompleted:
                                        widget.onSummaryAnimationCompleted,
                                    style: const TextStyle(
                                      fontFamily: 'IBM',
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF065F46),
                                      height: 1.65,
                                    ),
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

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.hasExtracted, required this.isExtracting});

  final bool hasExtracted;
  final bool isExtracting;

  @override
  Widget build(BuildContext context) {
    if (isExtracting) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 11,
              height: 11,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                color: AppColors.primary,
              ),
            ),
            SizedBox(width: 5),
            Text(
              'جاري التحليل',
              style: TextStyle(
                fontFamily: 'IBM',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      );
    }

    if (hasExtracted) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
              size: 13,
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
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: const Text(
        'جاهز للاستخراج',
        style: TextStyle(
          fontFamily: 'IBM',
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Color(0xFF64748B),
        ),
      ),
    );
  }
}

class _PageActionTile extends StatelessWidget {
  const _PageActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final bg = active ? AppColors.primary : Colors.white;
    final fg = active ? Colors.white : const Color(0xFF1E293B);
    final iconColor = active ? Colors.white : AppColors.primary;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(11),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: active ? AppColors.primary : const Color(0xFFE2E8F0),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: iconColor),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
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

class _CopyMiniButton extends StatelessWidget {
  const _CopyMiniButton({
    required this.text,
    required this.successMessage,
    this.color = const Color(0xFF475569),
  });

  final String text;
  final String successMessage;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'نسخ',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () async {
          HapticFeedback.lightImpact();
          await Clipboard.setData(ClipboardData(text: text));
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(successMessage)));
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(Icons.copy_rounded, size: 15, color: color),
        ),
      ),
    );
  }
}
