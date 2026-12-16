import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../../core/services/feature_quota_service.dart';
import '../../../../../core/services/tts_cache_service.dart';
import '../../../../../core/widgets/subscription_limit_hint.dart';
import '../../../../core/services/screen_protection_service.dart';
import '../../../../core/helpers/app_logger.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../novels/domain/novel_entities.dart';
import '../../../../novels/presentation/widgets/novel_chapter_quiz_screen.dart';
import '../../../../novels/presentation/widgets/novel_saved_words_screen.dart';
import '../../../../novels/presentation/widgets/novel_subscription_sheet.dart';
import '../../../../study/data/mlkit_ocr_service.dart';
import '../../../../study/data/ocr_quota_service.dart';
import '../../../../study/presentation/screens/study_ambience_mixer.dart';
import '../../../../study/presentation/screens/pdf_assistant_chat_screen.dart';
import '../../../../study/presentation/screens/quick_word_lookup_screen.dart';
import '../../../../study/presentation/widgets/link_summary_dialog.dart';
import '../../../../study/presentation/widgets/ocr_interactive_overlay.dart';
import '../../../../study/presentation/widgets/saved_study_exams_sheet.dart';
import '../../screens/ai_pdf_study_screen.dart';
import 'pdf_annotation_dialogs.dart';
import 'pdf_annotation_layer.dart';
import 'pdf_annotation_models.dart';
import 'pdf_editor_controller.dart';
import 'pdf_editor_toolbar.dart';
import 'pdf_existing_text_hint.dart';
import 'pdf_status_views.dart';
import 'pdf_word_translation_dialog.dart';

Map<int, OcrPageResult> _decodeSavedOcrPages(String content) {
  final decoded = jsonDecode(content);
  if (decoded is! Map) return const {};
  final loaded = <int, OcrPageResult>{};
  for (final entry in decoded.entries) {
    final pageNum = int.tryParse(entry.key.toString());
    if (pageNum == null || entry.value is! Map) continue;
    final map = Map<String, dynamic>.from(entry.value as Map);
    final w = (map['width'] as num?)?.toDouble();
    final h = (map['height'] as num?)?.toDouble();
    final words = <OcrWordBox>[];
    if (map['words'] case final List rawWords) {
      for (final item in rawWords.whereType<Map>()) {
        words.add(
          OcrWordBox(
            item['t']?.toString() ?? '',
            Rect.fromLTWH(
              (item['l'] as num?)?.toDouble() ?? 0,
              (item['top'] as num?)?.toDouble() ?? 0,
              (item['w'] as num?)?.toDouble() ?? 0,
              (item['h'] as num?)?.toDouble() ?? 0,
            ),
          ),
        );
      }
    }
    loaded[pageNum] = OcrPageResult(
      map['text']?.toString() ?? '',
      words,
      imageSize: w != null && h != null ? Size(w, h) : null,
    );
  }
  return loaded;
}

class PdfEditorScreen extends StatefulWidget {
  const PdfEditorScreen({
    super.key,
    required this.pdfUrl,
    required this.title,
    this.enableAmbientSounds = false,
    this.preventScreenshots = false,
  });

  final String pdfUrl;
  final String title;
  final bool enableAmbientSounds;
  final bool preventScreenshots;

  @override
  State<PdfEditorScreen> createState() => _PdfEditorScreenState();
}

class _PdfEditorScreenState extends State<PdfEditorScreen> {
  final Stopwatch _openingWatch = Stopwatch()..start();
  late final PdfEditorController editor;
  final PdfViewerController pdfController = PdfViewerController();
  AudioPlayer? _ttsPlayer;
  bool _isTranslationOpen = false;
  bool _isExtractingOcr = false;
  bool _showExistingTextHint = false;
  Timer? _existingTextHintTimer;
  bool _isOpeningAssistant = false;
  bool _ocrSelectionMode = false;
  bool _translationPositionInitialized = false;
  Offset _translationButtonOffset = const Offset(16, 220);
  Offset _highlightButtonOffset = const Offset(16, 276);
  Offset _undoHighlightButtonOffset = const Offset(16, 332);
  final TextEditingController _pageNumberController = TextEditingController();
  Offset _translationPosition = const Offset(16, 16);
  Size _translationSize = const Size(420, 600);
  final OcrQuotaService _ocrQuotaService = OcrQuotaService();
  final Map<int, OcrPageResult> _ocrPages = {};
  List<SavedStudyExam> _savedExams = [];
  FeatureQuotaSnapshot? _ocrQuotaSnapshot;
  final ValueNotifier<bool> _toolbarExpanded = ValueNotifier<bool>(true);

  @override
  void initState() {
    super.initState();
    ScreenProtectionService.allowCapture();
    editor = PdfEditorController(url: widget.pdfUrl, title: widget.title);
    editor.addListener(_loadingListener);
    editor.load();
    _loadOcrQuota();
  }

  Future<void> _loadOcrQuota() async {
    final s = await FeatureQuotaService.instance.getStatus(LimitedFeature.ocr);
    if (mounted) setState(() => _ocrQuotaSnapshot = s);
  }

  void _loadingListener() {
    if (mounted && (editor.loading || editor.localPath == null)) {
      setState(() {});
    }
    if (!editor.loading) {
      editor.removeListener(_loadingListener);
      if (editor.localPath != null) {
        _loadSavedOcrPages(editor.localPath!);
        _loadSavedExams(editor.localPath!);
      }
      if (mounted) setState(() {});
    }
  }

  Future<void> _loadSavedOcrPages(String pdfPath) async {
    try {
      final file = File('$pdfPath.ocr.json');
      if (!await file.exists()) return;
      final content = await file.readAsString();
      final loaded = await Isolate.run(() => _decodeSavedOcrPages(content));
      if (mounted && loaded.isNotEmpty) {
        setState(() => _ocrPages.addAll(loaded));
      }
    } catch (_) {}
  }

  Future<void> _saveOcrPages(String pdfPath) async {
    try {
      final file = File('$pdfPath.ocr.json');
      final data = <String, dynamic>{};
      for (final entry in _ocrPages.entries) {
        final r = entry.value;
        data[entry.key.toString()] = {
          'text': r.text,
          if (r.imageSize != null) 'width': r.imageSize!.width,
          if (r.imageSize != null) 'height': r.imageSize!.height,
          'words': [
            for (final w in r.words)
              {
                't': w.text,
                'l': w.bounds.left,
                'top': w.bounds.top,
                'w': w.bounds.width,
                'h': w.bounds.height,
              },
          ],
        };
      }
      await file.writeAsString(jsonEncode(data), flush: true);
    } catch (_) {}
  }

  @override
  void dispose() {
    _toolbarExpanded.dispose();
    _existingTextHintTimer?.cancel();
    _pageNumberController.dispose();
    editor.removeListener(_loadingListener);
    editor.dispose();
    _ttsPlayer?.dispose();
    ScreenProtectionService.restoreProtection();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      if (_isTranslationOpen) {
        setState(() => _isTranslationOpen = false);
        return;
      }
      await editor.saveNow();
      if (context.mounted) Navigator.of(context).pop(true);
    },
    child: Stack(
      fit: StackFit.expand,
      children: [
        Scaffold(
          backgroundColor: const Color(0xFFF1F5F9),
          floatingActionButtonLocation:
              Directionality.of(context) == TextDirection.rtl
              ? FloatingActionButtonLocation.startFloat
              : FloatingActionButtonLocation.endFloat,
          floatingActionButton: editor.localPath == null
              ? null
              : FloatingActionButton.extended(
                  onPressed: _isExtractingOcr ? null : _openPageAssistant,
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
          appBar: _appBar(),
          body: editor.loading
              ? PdfLoadingView(progress: editor.loadingProgress)
              : editor.localPath == null
              ? PdfErrorView(message: editor.error, onRetry: editor.load)
              : _workspace(),
        ),
        if (_showExistingTextHint)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 12,
            left: 16,
            right: 16,
            child: PdfExistingTextHint(
              onClose: () => setState(() => _showExistingTextHint = false),
            ),
          ),
        Visibility(
          visible: _isTranslationOpen,
          maintainState: true,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, screenConstraints) => Stack(
                fit: StackFit.expand,
                children: [
                  _FloatingTranslationOverlay(
                    constraints: screenConstraints,
                    initialPosition: _translationPositionInitialized
                        ? _translationPosition
                        : null,
                    initialSize: _translationSize,
                    onGeometryChanged: (position, size) {
                      _translationPositionInitialized = true;
                      _translationPosition = position;
                      _translationSize = size;
                    },
                    onClose: () => setState(() => _isTranslationOpen = false),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  PreferredSizeWidget _appBar() => AppBar(
    backgroundColor: Colors.white,
    foregroundColor: AppColors.textPrimary,
    elevation: 0,
    titleSpacing: 0,
    leading: IconButton(
      tooltip: 'إغلاق',
      onPressed: _close,
      icon: const Icon(Icons.close_rounded),
    ),
    centerTitle: false,
    title: Directionality(
      textDirection: TextDirection.ltr,
      child: Text(
        widget.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontFamily: 'IBM',
          fontWeight: FontWeight.w800,
          fontSize: 16,
          color: AppColors.textPrimary,
        ),
      ),
    ),
    actions: [
      AnimatedBuilder(
        animation: editor,
        builder: (_, _) => IconButton(
          tooltip: 'محفوظ داخل التطبيق',
          onPressed: _showOfflineStatus,
          icon: Icon(
            editor.availableOffline
                ? Icons.download_done_rounded
                : Icons.download_for_offline_outlined,
            color: editor.availableOffline
                ? const Color(0xFF059669)
                : AppColors.primary,
          ),
        ),
      ),
      IconButton(
        tooltip: 'خيارات الحفظ',
        onPressed: _save,
        icon: const Icon(Icons.save_rounded, color: AppColors.primary),
      ),
      ValueListenableBuilder<int>(
        valueListenable: editor.totalPagesNotifier,
        builder: (_, totalPages, _) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 52,
                height: 38,
                child: TextField(
                  controller: _pageNumberController,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submitPageNumber(),
                  decoration: const InputDecoration(
                    hintText: 'صفحة',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 4,
                    ),
                    border: OutlineInputBorder(),
                  ),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '/$totalPages',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              IconButton(
                tooltip: 'انتقال إلى الصفحة',
                visualDensity: VisualDensity.compact,
                onPressed: totalPages == 0 ? null : _submitPageNumber,
                icon: const Icon(
                  Icons.subdirectory_arrow_left_rounded,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _workspace() => Stack(
    fit: StackFit.expand,
    children: [
      Column(
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: _toolbarExpanded,
            builder: (context, expanded, child) => ClipRect(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: expanded
                    ? child!
                    : const SizedBox(width: double.infinity),
              ),
            ),
            child: ValueListenableBuilder<PdfToolMode>(
              valueListenable: editor.toolNotifier,
              builder: (_, tool, _) => AnimatedBuilder(
                animation: editor,
                builder: (_, _) => PdfEditorToolbar(
                  tool: tool,
                  color: editor.color,
                  canUndo: editor.canUndo,
                  onToolChanged: _setTool,
                  onColorChanged: editor.setColor,
                  onUndo: editor.undo,
                  onClear: _confirmClear,
                  onAi: _openAi,
                  onNotes: _openNotes,
                  onSavedWords: () => NovelSavedWordsScreen.open(context),
                  onSavedExams: _openSavedExams,
                ),
              ),
            ),
          ),
          // Non-overlapping OCR action bar + toolbar collapse toggle above PDF content
          ValueListenableBuilder<int>(
            valueListenable: editor.pageNotifier,
            builder: (context, currentPageIndex, _) {
              final currentPageNum = currentPageIndex + 1;
              final isExtracted = _ocrPages.containsKey(currentPageNum);
              return Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    bottom: BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_ocrQuotaSnapshot != null &&
                        !_ocrQuotaSnapshot!.hasSubscription) ...[
                      SubscriptionLimitHint(
                        snapshot: _ocrQuotaSnapshot,
                        compact: true,
                        onSubscribed: _loadOcrQuota,
                      ),
                      const SizedBox(height: 6),
                    ],
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: ValueListenableBuilder<int>(
                            valueListenable: editor.totalPagesNotifier,
                            builder: (_, totalPages, _) => Text(
                              totalPages > 0
                                  ? 'صفحة $currentPageNum / $totalPages'
                                  : 'صفحة $currentPageNum',
                              style: const TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF334155),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              physics: const BouncingScrollPhysics(
                                parent: AlwaysScrollableScrollPhysics(),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (isExtracted) ...[
                                    FilterChip(
                                      selected: _ocrSelectionMode,
                                      onSelected: (v) =>
                                          setState(() => _ocrSelectionMode = v),
                                      showCheckmark: false,
                                      backgroundColor: const Color(0xFFF1F5F9),
                                      selectedColor: AppColors.primary,
                                      side: BorderSide(
                                        color: _ocrSelectionMode
                                            ? AppColors.primary
                                            : const Color(0xFFCBD5E1),
                                      ),
                                      label: Text(
                                        'تحديد جملة',
                                        style: TextStyle(
                                          fontFamily: 'IBM',
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: _ocrSelectionMode
                                              ? Colors.white
                                              : const Color(0xFF334155),
                                        ),
                                      ),
                                      avatar: Icon(
                                        Icons.select_all_rounded,
                                        size: 14,
                                        color: _ocrSelectionMode
                                            ? Colors.white
                                            : AppColors.primary,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  FilledButton.icon(
                                    onPressed: _isExtractingOcr
                                        ? null
                                        : () => _extractCurrentPageText(
                                            pageNumber: currentPageNum,
                                          ),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: isExtracted
                                          ? const Color(0xFF059669)
                                          : AppColors.primary,
                                      foregroundColor: Colors.white,
                                      disabledBackgroundColor: AppColors.primary
                                          .withValues(alpha: 0.55),
                                      disabledForegroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 6,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    icon: _isExtractingOcr
                                        ? const SizedBox(
                                            width: 13,
                                            height: 13,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : Icon(
                                            isExtracted
                                                ? Icons.check_circle_rounded
                                                : Icons
                                                      .document_scanner_rounded,
                                            size: 15,
                                          ),
                                    label: Text(
                                      isExtracted
                                          ? 'تم الاستخراج'
                                          : 'التعرف علي نص الصفحة',
                                      style: const TextStyle(
                                        fontFamily: 'IBM',
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  ValueListenableBuilder<bool>(
                                    valueListenable: _toolbarExpanded,
                                    builder: (context, expanded, _) => Tooltip(
                                      message: expanded
                                          ? 'إخفاء شريط الأدوات'
                                          : 'إظهار شريط الأدوات',
                                      child: Material(
                                        color: expanded
                                            ? const Color(0xFFF1F5F9)
                                            : AppColors.primary.withValues(
                                                alpha: 0.12,
                                              ),
                                        borderRadius: BorderRadius.circular(10),
                                        clipBehavior: Clip.antiAlias,
                                        child: InkWell(
                                          onTap: () {
                                            HapticFeedback.selectionClick();
                                            _toolbarExpanded.value = !expanded;
                                          },
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: Border.all(
                                                color: expanded
                                                    ? const Color(0xFFCBD5E1)
                                                    : AppColors.primary
                                                        .withValues(alpha: 0.35),
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  expanded
                                                      ? Icons
                                                          .keyboard_arrow_up_rounded
                                                      : Icons
                                                          .tune_rounded,
                                                  size: 15,
                                                  color: expanded
                                                      ? const Color(0xFF334155)
                                                      : AppColors.primary,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  expanded
                                                      ? 'الأدوات'
                                                      : 'إظهار الأدوات',
                                                  style: TextStyle(
                                                    fontFamily: 'IBM',
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: expanded
                                                        ? const Color(
                                                            0xFF334155,
                                                          )
                                                        : AppColors.primary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
          Expanded(
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: PdfViewer.file(
                      editor.localPath!,
                      controller: pdfController,
                      params: PdfViewerParams(
                        layoutStrategy: const SequentialPagesLayout(
                          margin: 8,
                          spacing: 8,
                        ),
                        scrollPhysics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        interactionEndFrictionCoefficient: 0.0000045,
                        maxImageBytesCachedOnMemory: 160 * 1024 * 1024,
                        backgroundColor: const Color(0xFFF1F3F8),
                      textSelectionParams: const PdfTextSelectionParams(
                        enabled: true,
                        enableSelectionHandles: true,
                        showContextMenuAutomatically: true,
                      ),
                      customizeContextMenuItems: (params, items) {
                        items.insert(
                          0,
                          ContextMenuButtonItem(
                            label: 'نطق الكلمة',
                            onPressed: () async {
                              final text = await params.textSelectionDelegate
                                  .getSelectedText();
                              params.dismissContextMenu();
                              if (text.trim().isNotEmpty) {
                                _pronounceSelectedWord(text.trim());
                              }
                            },
                          ),
                        );
                        items.insert(
                          1,
                          ContextMenuButtonItem(
                            label: 'ترجمة المحدد',
                            onPressed: () async {
                              final text = await params.textSelectionDelegate
                                  .getSelectedText();
                              params.dismissContextMenu();
                              if (text.trim().isNotEmpty) {
                                final trimmed = text.trim();
                                final url = LinkSummaryDialog.extractFirstUrl(
                                  trimmed,
                                );
                                if (url != null &&
                                    trimmed.split(RegExp(r'\s+')).length <= 2) {
                                  if (mounted) {
                                    LinkSummaryDialog.show(context, url: url);
                                  }
                                } else {
                                  final pageContext =
                                      await _loadSelectablePageText(
                                        editor.localPath!,
                                        editor.currentPage + 1,
                                      );
                                  final context = _contextAroundSelection(
                                    pageContext ??
                                        _ocrPages[editor.currentPage + 1]
                                            ?.text ??
                                        trimmed,
                                    trimmed,
                                  );
                                  _translateSelectedWord(
                                    trimmed,
                                    params.anchorA,
                                    sentenceContext: context,
                                  );
                                }
                              }
                            },
                          ),
                        );
                      },
                      onViewerReady: (document, _) {
                        editor.setTotalPages(document.pages.length);
                        _pageNumberController.text =
                            '${editor.currentPage + 1}';
                        AppLogger.log(
                          'PDF viewer ready in ${_openingWatch.elapsedMilliseconds}ms; '
                          '${document.pages.length} pages',
                          name: 'PDF_PERF',
                        );
                      },
                      onPageChanged: (page) {
                        final pageNumber = page ?? 1;
                        editor.setPage(pageNumber - 1);
                        final nextText = '$pageNumber';
                        if (_pageNumberController.text != nextText) {
                          _pageNumberController.text = nextText;
                          _pageNumberController.selection =
                              TextSelection.collapsed(offset: nextText.length);
                        }
                      },
                      pageOverlaysBuilder: (context, pageRect, page) => [
                        if (_ocrPages[page.pageNumber] case final result?)
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final source = result.imageSize;
                              if (source == null)
                                return const SizedBox.shrink();
                              final scaleX =
                                  constraints.maxWidth / source.width;
                              final scaleY =
                                  constraints.maxHeight / source.height;
                              return OcrInteractiveOverlay(
                                words: result.words,
                                scaleX: scaleX,
                                scaleY: scaleY,
                                documentTitle: widget.title,
                                selectionMode: _ocrSelectionMode,
                                usePdfViewerGestures: true,
                              );
                            },
                          ),
                        PdfPageAnnotationLayer(
                          controller: editor,
                          pageIndex: page.pageNumber - 1,
                          onAddText: (page, position) =>
                              _editText(page: page, position: position),
                          onEditText: (text) => _editText(existing: text),
                          onAddNote: (page, position) =>
                              _editNote(page: page, position: position),
                          onEditNote: (note) => _editNote(existing: note),
                          onHighlightDeleted: _highlightDeleted,
                        ),
                      ],
                    ),
                  ),
                  ),
                  if (widget.enableAmbientSounds) const StudyAmbienceMixer(),
                  // AnimatedBuilder(
                  //   animation: editor,
                  //   builder: (_, _) {
                  //     if (editor.tool != PdfToolMode.highlight &&
                  //         editor.tool != PdfToolMode.text &&
                  //         editor.tool != PdfToolMode.note &&
                  //         editor.tool != PdfToolMode.scroll) {
                  //       return const SizedBox.shrink();
                  //     }
                  //     return Positioned(
                  //       top: 14,
                  //       left: 0,
                  //       right: 0,
                  //       child: Center(
                  //         child: Material(
                  //           elevation: 4,
                  //           shadowColor: Colors.black26,
                  //           borderRadius: BorderRadius.circular(30),
                  //           color: Colors.white.withValues(alpha: .96),
                  //           child: Padding(
                  //             padding: const EdgeInsets.symmetric(
                  //               horizontal: 10,
                  //               vertical: 5,
                  //             ),
                  //             child: Row(
                  //               mainAxisSize: MainAxisSize.min,
                  //               children: [
                  //                 FilledButton.icon(
                  //                   onPressed: () =>
                  //                       _setTool(PdfToolMode.scroll),
                  //                   icon: const Icon(
                  //                     Icons.pan_tool_outlined,
                  //                     size: 18,
                  //                     color: Colors.white,
                  //                   ),
                  //                   label: Text(
                  //                     editor.tool == PdfToolMode.scroll
                  //                         ? 'تصفح نشط'
                  //                         : 'تصفح',
                  //                     style: TextStyle(
                  //                       fontFamily: 'IBM',
                  //                       fontWeight: FontWeight.w700,
                  //                       color: Colors.white,
                  //                     ),
                  //                   ),
                  //                   style: FilledButton.styleFrom(
                  //                     backgroundColor: editor.tool == PdfToolMode.scroll
                  //                         ? const Color(0xFF059669)
                  //                         : const Color(0xFF6D28D9),
                  //                     foregroundColor: Colors.white,
                  //                     visualDensity: VisualDensity.compact,
                  //                     padding: const EdgeInsets.symmetric(
                  //                       horizontal: 14,
                  //                       vertical: 8,
                  //                     ),
                  //                     shape: RoundedRectangleBorder(
                  //                       borderRadius: BorderRadius.circular(20),
                  //                     ),
                  //                   ),
                  //                 ),
                  //                 const SizedBox(width: 8),
                  //                 FilledButton.icon(
                  //                   onPressed:
                  //                       editor.tool == PdfToolMode.highlight
                  //                       ? editor.undoHighlight
                  //                       : editor.undo,
                  //                   icon: const Icon(
                  //                     Icons.undo_rounded,
                  //                     size: 18,
                  //                     color: Color(0xFF6D28D9),
                  //                   ),
                  //                   label: const Text(
                  //                     'رجوع',
                  //                     style: TextStyle(
                  //                       fontFamily: 'IBM',
                  //                       fontWeight: FontWeight.w700,
                  //                       color: Color(0xFF6D28D9),
                  //                     ),
                  //                   ),
                  //                   style: FilledButton.styleFrom(
                  //                     backgroundColor: const Color(0xFFEDE9FE),
                  //                     foregroundColor: const Color(0xFF6D28D9),
                  //                     visualDensity: VisualDensity.compact,
                  //                     padding: const EdgeInsets.symmetric(
                  //                       horizontal: 14,
                  //                       vertical: 8,
                  //                     ),
                  //                     shape: RoundedRectangleBorder(
                  //                       borderRadius: BorderRadius.circular(20),
                  //                     ),
                  //                   ),
                  //                 ),
                  //               ],
                  //             ),
                  //           ),
                  //         ),
                  //       ),
                  //     );
                  //   },
                  // ),
                ],
              ),
            ),
          ),
        ],
      ),
      if (editor.localPath != null)
        _buildMovableFab(
          key: const ValueKey('translate-fab'),
          position: _translationButtonOffset,
          onPositionChanged: (position) => _translationButtonOffset = position,
          child: FloatingActionButton.small(
            heroTag: 'pdf-translate-${widget.title}',
            tooltip: _isTranslationOpen ? 'إغلاق الترجمة' : 'ترجمة سريعة',
            backgroundColor: Colors.white,
            foregroundColor: const Color(0xFF6D28D9),
            onPressed: () =>
                setState(() => _isTranslationOpen = !_isTranslationOpen),
            child: const Icon(Icons.translate_rounded),
          ),
        ),
      _buildMovableFab(
        key: const ValueKey('highlight-fab'),
        position: _highlightButtonOffset,
        onPositionChanged: (position) => _highlightButtonOffset = position,
        child: ValueListenableBuilder<PdfToolMode>(
          valueListenable: editor.toolNotifier,
          builder: (context, tool, _) {
            final highlighting = tool == PdfToolMode.highlight;
            return FloatingActionButton.small(
              heroTag: 'pdf-mode-${widget.title}',
              tooltip: highlighting ? 'العودة إلى التصفح' : 'تفعيل التظليل',
              backgroundColor: highlighting
                  ? const Color(0xFF059669)
                  : const Color(0xFF6D28D9),
              foregroundColor: Colors.white,
              onPressed: () => _setTool(
                highlighting ? PdfToolMode.scroll : PdfToolMode.highlight,
              ),
              child: Icon(
                highlighting
                    ? Icons.pan_tool_outlined
                    : Icons.border_color_rounded,
              ),
            );
          },
        ),
      ),
      ValueListenableBuilder<PdfToolMode>(
        valueListenable: editor.toolNotifier,
        builder: (context, tool, _) => tool == PdfToolMode.highlight
            ? _buildMovableFab(
                key: const ValueKey('undo-highlight-fab'),
                position: _undoHighlightButtonOffset,
                onPositionChanged: (position) =>
                    _undoHighlightButtonOffset = position,
                child: FloatingActionButton.small(
                  heroTag: 'pdf-undo-highlight-${widget.title}',
                  tooltip: 'تراجع عن آخر تظليل',
                  backgroundColor: const Color(0xFFEDE9FE),
                  foregroundColor: const Color(0xFF6D28D9),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    editor.undoHighlight();
                  },
                  child: const Icon(Icons.undo_rounded),
                ),
              )
            : const SizedBox.shrink(),
      ),
    ],
  );

  Widget _buildMovableFab({
    required Key key,
    required Offset position,
    required ValueChanged<Offset> onPositionChanged,
    required Widget child,
  }) => _MovablePdfFab(
    key: key,
    initialPosition: position,
    onPositionChanged: onPositionChanged,
    child: child,
  );

  Future<void> _editText({
    int? page,
    Offset? position,
    PdfTextAnnotation? existing,
  }) async {
    final draft =
        existing?.copy() ??
        PdfTextAnnotation(
          id: 'text_${DateTime.now().microsecondsSinceEpoch}',
          pageIndex: page ?? editor.currentPage,
          position: position!,
          text: '',
          fontSize: editor.preferredFontSize,
        );
    final result = await showTextAnnotationEditor(
      context,
      draft,
      isNew: existing == null,
    );
    if (result == null) return;
    if (result.delete) {
      editor.deleteText(existing!);
    } else {
      editor.preferredFontSize = result.value!.fontSize;
      if (existing == null) {
        editor.addText(result.value!);
        editor.setTool(PdfToolMode.scroll);
      } else {
        editor.updateText(existing, result.value!);
      }
    }
  }

  Future<void> _editNote({
    int? page,
    Offset? position,
    PdfNote? existing,
  }) async {
    final draft =
        existing?.copy() ??
        PdfNote(
          id: 'note_${DateTime.now().microsecondsSinceEpoch}',
          pageIndex: page ?? editor.currentPage,
          position: position!,
          text: '',
          color: Colors.white,
          createdAt: DateTime.now(),
          size: 140,
          isPinned: false,
        );
    final result = await showNoteEditor(
      context,
      draft,
      isNew: existing == null,
    );
    if (result == null) return;
    if (result.delete) {
      editor.deleteNote(existing!);
    } else if (existing == null) {
      editor.addNote(result.value!);
      editor.setTool(PdfToolMode.scroll);
    } else {
      editor.updateNote(existing, result.value!);
    }
  }

  Future<void> _openNotes() async {
    final note = await showDocumentNotes(context, editor.document);
    if (note == null) return;
    await pdfController.goToPage(pageNumber: note.pageIndex + 1);
    editor.setPage(note.pageIndex);
  }

  void _openAi() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            AiPdfStudyScreen(pdfPath: editor.localPath!, title: widget.title),
      ),
    );
  }

  Future<void> _save() async {
    final withAnnotations = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'طريقة حفظ ملف PDF',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(
                  Icons.layers_rounded,
                  color: AppColors.primary,
                ),
                title: const Text('حفظ بالتعديلات'),
                subtitle: const Text(
                  'يحتفظ بالتظليل والكتابة والملاحظات عند فتح الملف مرة أخرى.',
                ),
                onTap: () => Navigator.pop(context, true),
              ),
              ListTile(
                leading: const Icon(
                  Icons.picture_as_pdf_outlined,
                  color: Color(0xFF059669),
                ),
                title: const Text('حفظ بدون التعديلات'),
                subtitle: const Text(
                  'يحتفظ بنسخة PDF الأصلية ويمسح الشخبطة والتعليقات المحفوظة.',
                ),
                onTap: () => Navigator.pop(context, false),
              ),
            ],
          ),
        ),
      ),
    );
    if (withAnnotations == null) return;
    if (withAnnotations) {
      await editor.saveNow();
    } else {
      await editor.saveWithoutAnnotations();
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          withAnnotations
              ? 'تم حفظ الملف بالتعديلات'
              : 'تم حفظ النسخة الأصلية بدون تعديلات',
        ),
      ),
    );
  }

  Future<void> _close() async {
    await editor.saveNow();
    if (mounted) Navigator.of(context).pop(true);
  }

  void _showOfflineStatus() => ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('الملف محفوظ بأمان ومتاح بدون إنترنت')),
  );

  void _highlightDeleted() => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: const Text('تم حذف التظليل'),
      action: SnackBarAction(label: 'تراجع', onPressed: editor.undo),
    ),
  );

  Future<void> _goToPdfPage(int pageNumber) async {
    final target = pageNumber.clamp(1, editor.totalPages);
    await pdfController.goToPage(pageNumber: target);
    editor.setPage(target - 1);
  }

  Future<void> _submitPageNumber() async {
    final page = int.tryParse(_pageNumberController.text.trim());
    if (page == null || page < 1 || page > editor.totalPages) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('أدخل رقم صفحة من 1 إلى ${editor.totalPages}.')),
      );
      return;
    }
    await _goToPdfPage(page);
  }

  void _setTool(PdfToolMode tool) {
    HapticFeedback.selectionClick();
    editor.setTool(tool);
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('مسح تعديلات الصفحة؟'),
        content: const Text('يمكنك التراجع بعد المسح من زر التراجع.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('مسح'),
          ),
        ],
      ),
    );
    if (confirmed == true) editor.clearPage();
  }

  Future<void> _pronounceSelectedWord(String text) async {
    final clean = text
        .replaceAll(
          RegExp(r"^[^a-zA-Z0-9\u0600-\u06FF]+|[^a-zA-Z0-9\u0600-\u06FF]+$"),
          '',
        )
        .trim();
    if (clean.isEmpty) return;
    try {
      _ttsPlayer ??= AudioPlayer();
      await TtsCacheService.instance.pronounce(_ttsPlayer!, clean);
    } catch (_) {}
  }

  String _contextAroundSelection(String pageText, String selectedText) {
    final normalized = pageText.replaceAll(RegExp(r'\s+'), ' ').trim();
    final selected = selectedText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty || selected.isEmpty) return pageText;
    final index = normalized.toLowerCase().indexOf(selected.toLowerCase());
    if (index < 0) return normalized;
    final start = math.max(0, index - 360);
    final end = math.min(normalized.length, index + selected.length + 360);
    return normalized.substring(start, end);
  }

  void _translateSelectedWord(
    String text,
    Offset anchor, {
    String sentenceContext = '',
  }) {
    PdfWordTranslationDialog.show(
      context,
      word: text,
      pdfTitle: widget.title,
      sentenceContext: sentenceContext,
      anchor: anchor,
    );
  }

  Future<void> _extractCurrentPageText({int? pageNumber}) async {
    final pdfPath = editor.localPath;
    if (_isExtractingOcr || pdfPath == null) return;

    setState(() => _isExtractingOcr = true);
    try {
      pageNumber ??= editor.currentPage + 1;
      final selectableText = await _loadSelectablePageText(pdfPath, pageNumber);
      if (selectableText != null) {
        // Keep a page sidecar even when the PDF already has a text layer. This
        // makes the page text available after the PDF is closed and reopened.
        if (mounted) {
          setState(() {
            _ocrPages[pageNumber!] = OcrPageResult(selectableText, const []);
          });
          await _saveOcrPages(pdfPath);
          _showSelectableTextHint();
        }
        return;
      }

      final quota = await _ocrQuotaService.consumePages(1);
      await _loadOcrQuota();
      if (!mounted) return;
      if (!quota.allowed) {
        final ok = await NovelSubscriptionSheet.show(
          context,
          message:
              'انتهت الحصة المجانية لاستخراج النص (15 مرة شهريًا). اشترك لفتح عدد غير محدود.',
        );
        if (ok == true && mounted) await _loadOcrQuota();
        return;
      }

      final result = await MlkitOcrService.instance.extractPageFromPdfPage(
        pdfPath: pdfPath,
        pageNumber: pageNumber,
      );
      if (!mounted) return;
      setState(() {
        _ocrPages[pageNumber!] = result;
        _ocrSelectionMode = false;
      });
      await _saveOcrPages(pdfPath);
      if (result.words.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('لم يتم العثور على نص واضح في هذه الصفحة.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر استخراج النص من الصفحة: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _isExtractingOcr = false);
    }
  }

  Future<String?> _loadSelectablePageText(
    String pdfPath,
    int pageNumber,
  ) async {
    PdfDocument? document;
    try {
      document = await PdfDocument.openFile(pdfPath);
      if (pageNumber < 1 || pageNumber > document.pages.length) return null;
      final text = await document.pages[pageNumber - 1].loadText();
      final readable = text?.fullText.trim() ?? '';
      if (readable.length < 12 || readable.split(RegExp(r'\s+')).length < 2) {
        return null;
      }
      return readable;
    } catch (_) {
      return null;
    } finally {
      await document?.dispose();
    }
  }

  void _showSelectableTextHint() {
    _existingTextHintTimer?.cancel();
    setState(() => _showExistingTextHint = true);
    _existingTextHintTimer = Timer(const Duration(seconds: 7), () {
      if (mounted) setState(() => _showExistingTextHint = false);
    });
  }

  String _examIdFor(List<NovelChapterQuestion> questions) {
    final raw = questions.map((q) => q.question).join('|');
    return 'study_exam_${md5.convert(utf8.encode(raw)).toString()}';
  }

  Future<void> _loadSavedExams(String pdfPath) async {
    try {
      final list = <SavedStudyExam>[];
      final examsFile = File('$pdfPath.exams.json');
      if (await examsFile.exists()) {
        final decoded = jsonDecode(await examsFile.readAsString());
        if (decoded is List) {
          for (final item in decoded.whereType<Map>()) {
            final exam = SavedStudyExam.fromJson(
              Map<String, dynamic>.from(item),
            );
            if (exam.questions.isNotEmpty) list.add(exam);
          }
        }
      } else {
        final legacyFile = File('$pdfPath.exam.json');
        if (await legacyFile.exists()) {
          final decoded = jsonDecode(await legacyFile.readAsString());
          if (decoded is List) {
            final qs = decoded
                .whereType<Map>()
                .map(
                  (m) => NovelChapterQuestion.fromMap(
                    Map<String, dynamic>.from(m),
                  ),
                )
                .toList();
            if (qs.isNotEmpty) {
              list.add(
                SavedStudyExam(
                  id: _examIdFor(qs),
                  title: 'امتحان ${widget.title}',
                  pageNumbers: const [],
                  questions: qs,
                  createdAt: DateTime.now(),
                ),
              );
            }
          }
        }
      }
      if (mounted) {
        setState(() => _savedExams = list);
      }
    } catch (_) {}
  }

  Future<void> _persistSavedExams(String pdfPath) async {
    try {
      final examsFile = File('$pdfPath.exams.json');
      await examsFile.writeAsString(
        jsonEncode([for (final e in _savedExams) e.toJson()]),
        flush: true,
      );
    } catch (_) {}
  }

  Future<void> _recordExamScore(String examId, int score) async {
    final pdfPath = editor.localPath;
    final idx = _savedExams.indexWhere((e) => e.id == examId);
    if (idx < 0) return;
    setState(() {
      _savedExams[idx] = _savedExams[idx].withScore(score);
    });
    if (pdfPath != null) {
      await _persistSavedExams(pdfPath);
    }
  }

  Future<void> _openSavedExams() async {
    final pdfPath = editor.localPath;
    if (pdfPath != null && _savedExams.isEmpty) {
      await _loadSavedExams(pdfPath);
    }
    if (!mounted) return;
    await SavedStudyExamsSheet.show(
      context,
      documentTitle: widget.title,
      exams: _savedExams,
      onOpenExam: (exam) async {
        final chapter = NovelChapter(
          id: exam.id,
          title: exam.title,
          order: 1,
          text: _ocrPages.values.map((e) => e.text).join('\n\n'),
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

  Future<void> _openPageAssistant() async {
    final pdfPath = editor.localPath;
    if (pdfPath == null || _isOpeningAssistant) return;
    setState(() => _isOpeningAssistant = true);
    try {
      final pageNumber = editor.currentPage + 1;
      final text =
          _ocrPages[pageNumber]?.text ??
          await MlkitOcrService.instance.extractTextFromPdfPage(
            pdfPath: pdfPath,
            pageNumber: pageNumber,
          );

      if (_savedExams.isEmpty) {
        await _loadSavedExams(pdfPath);
      }
      final savedExam = _savedExams.isNotEmpty
          ? _savedExams.first.questions
          : const <NovelChapterQuestion>[];

      // Build 0-based page map from all extracted OCR pages + current page
      final pagesMap = <int, String>{
        for (final entry in _ocrPages.entries)
          if (entry.value.text.trim().isNotEmpty)
            (entry.key - 1): entry.value.text,
      };
      if (text.trim().isNotEmpty) {
        pagesMap[pageNumber - 1] = text;
      }

      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => PdfAssistantChatScreen(
            pageText: text,
            pagesTexts: pagesMap.isNotEmpty ? pagesMap : null,
            pdfPath: pdfPath,
            totalPages: editor.totalPages > 0 ? editor.totalPages : null,
            cacheKey: pdfPath,
            onExtractPageText: (pageIdx) async {
              final pNum = pageIdx + 1;
              if (_ocrPages[pNum]?.text.trim().isNotEmpty == true) {
                return _ocrPages[pNum]!.text;
              }
              final res = await MlkitOcrService.instance.extractPageFromPdfPage(
                pdfPath: pdfPath,
                pageNumber: pNum,
              );
              if (res.text.trim().isNotEmpty && mounted) {
                setState(() => _ocrPages[pNum] = res);
                await _saveOcrPages(pdfPath);
              }
              return res.text;
            },
            documentTitle: widget.title,
            savedExamQuestions: savedExam,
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
                  _savedExams.removeWhere((e) => e.id == examId);
                  _savedExams.insert(0, newExam);
                });
              }
              await _persistSavedExams(pdfPath);
            },
            onExamCompleted: (examId, correctCount, totalCount) async {
              await _recordExamScore(examId, correctCount);
            },
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر قراءة الصفحة: $error')));
      }
    } finally {
      if (mounted) setState(() => _isOpeningAssistant = false);
    }
  }
}

class _FloatingTranslationOverlay extends StatefulWidget {
  const _FloatingTranslationOverlay({
    required this.constraints,
    required this.initialSize,
    required this.onGeometryChanged,
    required this.onClose,
    this.initialPosition,
  });

  final BoxConstraints constraints;
  final Offset? initialPosition;
  final Size initialSize;
  final void Function(Offset position, Size size) onGeometryChanged;
  final VoidCallback onClose;

  @override
  State<_FloatingTranslationOverlay> createState() =>
      _FloatingTranslationOverlayState();
}

class _FloatingTranslationOverlayState
    extends State<_FloatingTranslationOverlay> {
  static const _margin = 12.0;

  late final ValueNotifier<({Offset position, Size size})> _geometry;
  late final Widget _lookupChild;
  late Size _restoredSize;

  double get _maxWidth =>
      (widget.constraints.maxWidth - _margin * 2).clamp(0.0, double.infinity);

  double get _maxHeight =>
      (widget.constraints.maxHeight - _margin * 2).clamp(0.0, double.infinity);

  double get _minWidth => _maxWidth.clamp(0.0, 290.0);

  double get _minHeight => _maxHeight.clamp(0.0, 360.0);

  ({Offset position, Size size}) _clampGeometry(Offset rawPos, Size rawSize) {
    final width = rawSize.width.clamp(_minWidth, _maxWidth).toDouble();
    final height = rawSize.height.clamp(_minHeight, _maxHeight).toDouble();
    final maxLeft = (widget.constraints.maxWidth - width - _margin).clamp(
      _margin,
      double.infinity,
    );
    final maxTop = (widget.constraints.maxHeight - height - _margin).clamp(
      _margin,
      double.infinity,
    );
    return (
      position: Offset(
        rawPos.dx.clamp(_margin, maxLeft).toDouble(),
        rawPos.dy.clamp(_margin, maxTop).toDouble(),
      ),
      size: Size(width, height),
    );
  }

  @override
  void initState() {
    super.initState();
    final clampedSize = Size(
      widget.initialSize.width.clamp(_minWidth, _maxWidth).toDouble(),
      widget.initialSize.height.clamp(_minHeight, _maxHeight).toDouble(),
    );
    final defaultPos = Offset(
      (widget.constraints.maxWidth - clampedSize.width - _margin).clamp(
        _margin,
        double.infinity,
      ),
      _margin,
    );
    final initial = _clampGeometry(
      widget.initialPosition ?? defaultPos,
      clampedSize,
    );
    _geometry = ValueNotifier(initial);
    _restoredSize = initial.size;
    widget.onGeometryChanged(initial.position, initial.size);

    _lookupChild = RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          boxShadow: const [
            BoxShadow(
              color: Color(0x3D0F172A),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: QuickWordLookupScreen(
          compact: true,
          onMove: _move,
          onClose: widget.onClose,
        ),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant _FloatingTranslationOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.constraints != widget.constraints) {
      final current = _geometry.value;
      final clamped = _clampGeometry(current.position, current.size);
      _geometry.value = clamped;
      widget.onGeometryChanged(clamped.position, clamped.size);
    }
  }

  @override
  void dispose() {
    _geometry.dispose();
    super.dispose();
  }

  void _move(Offset delta) {
    final current = _geometry.value;
    final next = _clampGeometry(current.position + delta, current.size);
    if (next.position == current.position) return;
    _geometry.value = next;
    widget.onGeometryChanged(next.position, next.size);
  }

  void _resize(DragUpdateDetails details) {
    final current = _geometry.value;
    final next = _clampGeometry(
      current.position,
      Size(
        current.size.width + details.delta.dx,
        current.size.height + details.delta.dy,
      ),
    );
    if (next == current) return;
    _geometry.value = next;
    if (!_isExpanded(next.size)) _restoredSize = next.size;
    widget.onGeometryChanged(next.position, next.size);
  }

  bool _isExpanded(Size size) =>
      size.width >= (_maxWidth * 0.85) || size.height >= (_maxHeight * 0.85);

  void _toggleExpand() {
    final current = _geometry.value;
    final expanded = _isExpanded(current.size);
    if (!expanded) _restoredSize = current.size;
    final targetSize = expanded ? _restoredSize : Size(_maxWidth, _maxHeight);
    final next = _clampGeometry(current.position, targetSize);
    _geometry.value = next;
    widget.onGeometryChanged(next.position, next.size);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<({Offset position, Size size})>(
      valueListenable: _geometry,
      child: _lookupChild,
      builder: (context, geom, child) {
        final expanded = _isExpanded(geom.size);
        return Positioned(
          left: geom.position.dx,
          top: geom.position.dy,
          width: geom.size.width,
          height: geom.size.height,
          child: Stack(
            children: [
              Positioned.fill(child: child!),
              Positioned(
                right: 10,
                bottom: 10,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeDownRight,
                  child: Tooltip(
                    message: expanded
                        ? 'اضغط للتصغير أو اسحب لتغيير الحجم'
                        : 'اضغط للتكبير أو اسحب لتغيير الحجم',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggleExpand,
                      onPanUpdate: _resize,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: AppColors.primary.withValues(alpha: .35),
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.textPrimary.withValues(
                                alpha: .12,
                              ),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                expanded
                                    ? Icons.close_fullscreen_rounded
                                    : Icons.open_in_full_rounded,
                                color: AppColors.primary,
                                size: 15,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                expanded ? 'تصغير' : 'تكبير / سحب',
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
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MovablePdfFab extends StatefulWidget {
  const _MovablePdfFab({
    super.key,
    required this.initialPosition,
    required this.onPositionChanged,
    required this.child,
  });

  final Offset initialPosition;
  final ValueChanged<Offset> onPositionChanged;
  final Widget child;

  @override
  State<_MovablePdfFab> createState() => _MovablePdfFabState();
}

class _MovablePdfFabState extends State<_MovablePdfFab> {
  late Offset _position = widget.initialPosition;

  @override
  Widget build(BuildContext context) => Positioned(
    left: _position.dx,
    top: _position.dy,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: (details) {
        final size = MediaQuery.sizeOf(context);
        final next = Offset(
          (_position.dx + details.delta.dx).clamp(4.0, size.width - 60),
          (_position.dy + details.delta.dy).clamp(90.0, size.height - 60),
        );
        setState(() => _position = next);
        widget.onPositionChanged(next);
      },
      child: widget.child,
    ),
  );
}
