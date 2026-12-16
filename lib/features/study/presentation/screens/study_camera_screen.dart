import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/word_image_zoom_viewer.dart';
import '../../../core/theme/app_colors.dart';

/// Camera screen supporting single-page or multi-page capture in one session.
/// Optimized for 120fps preview & thumbnail scrolling with isolated rebuilds,
/// tap-to-focus, flash/grid controls, and a bottom filmstrip.
class StudyCameraScreen extends StatefulWidget {
  const StudyCameraScreen({super.key, this.multiPage = true});

  final bool multiPage;

  @override
  State<StudyCameraScreen> createState() => _StudyCameraScreenState();
}

class _StudyCameraScreenState extends State<StudyCameraScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;
  FlashMode _flashMode = FlashMode.auto;
  bool _showGrid = true;
  String? _error;

  final ValueNotifier<List<String>> _capturedPaths = ValueNotifier<List<String>>(
    const [],
  );
  final ValueNotifier<bool> _busy = ValueNotifier<bool>(false);
  final ValueNotifier<Offset?> _focusPoint = ValueNotifier<Offset?>(null);
  final ScrollController _stripController = ScrollController();
  Timer? _focusHideTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      controller.dispose();
      _controller = null;
    } else if (state == AppLifecycleState.resumed) {
      _initCamera(_cameras[_cameraIndex]);
    }
  }

  Future<void> _open() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw StateError('لا توجد كاميرا متاحة');
      _cameras = cameras;
      final backIdx = cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
      );
      _cameraIndex = backIdx >= 0 ? backIdx : 0;
      await _initCamera(_cameras[_cameraIndex]);
    } catch (error) {
      if (mounted) setState(() => _error = 'تعذر فتح الكاميرا: $error');
    }
  }

  Future<void> _initCamera(CameraDescription description) async {
    final prev = _controller;
    if (prev != null) {
      await prev.dispose();
    }
    final controller = CameraController(
      description,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    try {
      await controller.initialize();
      await controller.setFlashMode(_flashMode).catchError((_) {});
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _error = null;
      });
    } catch (error) {
      await controller.dispose();
      if (mounted) setState(() => _error = 'تعذر فتح الكاميرا: $error');
    }
  }

  Future<void> _cycleFlash() async {
    final next = switch (_flashMode) {
      FlashMode.auto => FlashMode.always,
      FlashMode.always => FlashMode.off,
      _ => FlashMode.auto,
    };
    HapticFeedback.selectionClick();
    setState(() => _flashMode = next);
    try {
      await _controller?.setFlashMode(next);
    } catch (_) {}
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _busy.value) return;
    HapticFeedback.selectionClick();
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    await _initCamera(_cameras[_cameraIndex]);
  }

  Future<void> _handleFocusTap(
    TapUpDetails details,
    BoxConstraints constraints,
  ) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final dx = (details.localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0);
    final dy = (details.localPosition.dy / constraints.maxHeight).clamp(
      0.0,
      1.0,
    );
    _focusPoint.value = details.localPosition;
    _focusHideTimer?.cancel();
    _focusHideTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) _focusPoint.value = null;
    });
    try {
      await controller.setFocusPoint(Offset(dx, dy));
      await controller.setExposurePoint(Offset(dx, dy));
    } catch (_) {}
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _busy.value) {
      return;
    }
    HapticFeedback.mediumImpact();
    _busy.value = true;
    try {
      final photo = await controller.takePicture();
      if (!mounted) return;
      if (!widget.multiPage) {
        Navigator.pop(context, [photo.path]);
        return;
      }
      final updated = [..._capturedPaths.value, photo.path];
      _capturedPaths.value = updated;
      _busy.value = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_stripController.hasClients) {
          _stripController.animateTo(
            _stripController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          );
        }
      });
    } catch (error) {
      if (mounted) {
        _busy.value = false;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر التقاط الصورة: $error')));
      }
    }
  }

  void _removeAt(int index) {
    HapticFeedback.selectionClick();
    final updated = List<String>.from(_capturedPaths.value)..removeAt(index);
    _capturedPaths.value = updated;
  }

  void _clearAll() {
    HapticFeedback.selectionClick();
    _capturedPaths.value = const [];
  }

  void _finishSession() {
    final paths = _capturedPaths.value;
    if (paths.isEmpty) return;
    HapticFeedback.lightImpact();
    Navigator.pop(context, List<String>.from(paths));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusHideTimer?.cancel();
    _capturedPaths.dispose();
    _busy.dispose();
    _focusPoint.dispose();
    _stripController.dispose();
    _controller?.dispose();
    super.dispose();
  }

  IconData get _flashIcon => switch (_flashMode) {
        FlashMode.always => Icons.flash_on_rounded,
        FlashMode.off => Icons.flash_off_rounded,
        _ => Icons.flash_auto_rounded,
      };

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Column(
          children: [
            // Live Camera Viewport
            Expanded(
              child: ClipRect(
                child: LayoutBuilder(
                  builder: (context, constraints) => Stack(
                    fit: StackFit.expand,
                    children: [
                      // Camera preview isolated in RepaintBoundary
                      RepaintBoundary(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (d) => _handleFocusTap(d, constraints),
                          child: Center(
                            child: _error != null
                                ? Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Text(
                                      _error!,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontFamily: 'IBM',
                                        fontSize: 14,
                                      ),
                                    ),
                                  )
                                : _controller == null
                                    ? const CircularProgressIndicator(
                                        color: Colors.white,
                                      )
                                    : CameraPreview(_controller!),
                          ),
                        ),
                      ),

                      // Subtle document framing guide
                      if (_showGrid && _controller != null && _error == null)
                        const IgnorePointer(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _DocumentFramePainter(),
                              child: SizedBox.expand(),
                            ),
                          ),
                        ),

                      // Tap-to-focus reticle
                      ValueListenableBuilder<Offset?>(
                        valueListenable: _focusPoint,
                        builder: (context, pos, _) {
                          if (pos == null) return const SizedBox.shrink();
                          return Positioned(
                            left: pos.dx - 28,
                            top: pos.dy - 28,
                            child: IgnorePointer(
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(begin: 1.25, end: 1.0),
                                duration: const Duration(milliseconds: 180),
                                curve: Curves.easeOutCubic,
                                builder: (context, scale, child) =>
                                    Transform.scale(scale: scale, child: child),
                                child: Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: const Color(0xFFFBBF24),
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),

                      // Top floating toolbar
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: SafeArea(
                          bottom: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                            child: Row(
                              children: [
                                _CameraPillIconButton(
                                  icon: Icons.close_rounded,
                                  tooltip: 'إغلاق',
                                  onPressed: () => Navigator.pop(context),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Center(
                                    child: ValueListenableBuilder<List<String>>(
                                      valueListenable: _capturedPaths,
                                      builder: (context, paths, _) => Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 7,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xA60F172A),
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                          border: Border.all(
                                            color: Colors.white.withValues(
                                              alpha: 0.16,
                                            ),
                                          ),
                                        ),
                                        child: Text(
                                          paths.isEmpty
                                              ? 'تصوير صفحة'
                                              : 'تم التقاط ${paths.length} ${paths.length == 1 ? 'صفحة' : 'صفحات'}',
                                          style: const TextStyle(
                                            fontFamily: 'IBM',
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _CameraPillIconButton(
                                  icon: _flashIcon,
                                  tooltip: 'الفلاش',
                                  onPressed: _cycleFlash,
                                ),
                                const SizedBox(width: 6),
                                _CameraPillIconButton(
                                  icon: _showGrid
                                      ? Icons.grid_on_rounded
                                      : Icons.grid_off_rounded,
                                  tooltip: 'إطار التصوير',
                                  active: _showGrid,
                                  onPressed: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _showGrid = !_showGrid);
                                  },
                                ),
                                if (_cameras.length > 1) ...[
                                  const SizedBox(width: 6),
                                  _CameraPillIconButton(
                                    icon: Icons.cameraswitch_rounded,
                                    tooltip: 'تبديل الكاميرا',
                                    onPressed: _switchCamera,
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
              ),
            ),

            // Bottom filmstrip + shutter control dock
            Container(
              color: const Color(0xFF090D16),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Horizontal filmstrip for captured pages
                    if (widget.multiPage)
                      ValueListenableBuilder<List<String>>(
                        valueListenable: _capturedPaths,
                        builder: (context, paths, _) => AnimatedSize(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          child: paths.isEmpty
                              ? const SizedBox(width: double.infinity)
                              : Container(
                                  height: 92,
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(
                                        color: Colors.white.withValues(
                                          alpha: 0.08,
                                        ),
                                      ),
                                    ),
                                  ),
                                  child: ListView.separated(
                                    controller: _stripController,
                                    scrollDirection: Axis.horizontal,
                                    physics: const BouncingScrollPhysics(
                                      parent: AlwaysScrollableScrollPhysics(),
                                    ),
                                    cacheExtent: 420,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 8,
                                    ),
                                    itemCount: paths.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: 10),
                                    itemBuilder: (context, index) =>
                                        RepaintBoundary(
                                      child: _CapturedPageThumb(
                                        path: paths[index],
                                        pageNumber: index + 1,
                                        onTap: () => WordImageZoomViewer.open(
                                          context,
                                          word: 'صفحة ${index + 1}',
                                          imageFile: File(paths[index]),
                                        ),
                                        onRemove: () => _removeAt(index),
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ),

                    // Balanced 3-slot shutter bar
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                      child: ValueListenableBuilder<List<String>>(
                        valueListenable: _capturedPaths,
                        builder: (context, paths, _) => Row(
                          children: [
                            // Start slot: Clear all or spacer
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: widget.multiPage && paths.isNotEmpty
                                    ? TextButton.icon(
                                        onPressed: _clearAll,
                                        style: TextButton.styleFrom(
                                          foregroundColor: Colors.white70,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 8,
                                          ),
                                        ),
                                        icon: const Icon(
                                          Icons.delete_sweep_outlined,
                                          size: 18,
                                        ),
                                        label: const Text(
                                          'مسح',
                                          style: TextStyle(
                                            fontFamily: 'IBM',
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ),

                            // Center slot: Pro Shutter Button
                            ValueListenableBuilder<bool>(
                              valueListenable: _busy,
                              builder: (context, isBusy, _) => _ShutterButton(
                                busy: isBusy,
                                onTap: _capture,
                              ),
                            ),

                            // End slot: Done button
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 200),
                                  switchInCurve: Curves.easeOutCubic,
                                  child: widget.multiPage && paths.isNotEmpty
                                      ? FilledButton.icon(
                                          key: const ValueKey('done_btn'),
                                          onPressed: _finishSession,
                                          style: FilledButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFF059669,
                                            ),
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 11,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(24),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.check_rounded,
                                            size: 18,
                                          ),
                                          label: Text(
                                            'تم (${paths.length})',
                                            style: const TextStyle(
                                              fontFamily: 'IBM',
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13,
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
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

class _CameraPillIconButton extends StatelessWidget {
  const _CameraPillIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: active
              ? AppColors.primary.withValues(alpha: 0.88)
              : const Color(0xA60F172A),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: 40,
              height: 40,
              child: Icon(icon, color: Colors.white, size: 20),
            ),
          ),
        ),
      );
}

class _ShutterButton extends StatefulWidget {
  const _ShutterButton({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback onTap;

  @override
  State<_ShutterButton> createState() => _ShutterButtonState();
}

class _ShutterButtonState extends State<_ShutterButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        if (!widget.busy) widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.92 : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: Container(
          width: 74,
          height: 74,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3.5),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.busy ? Colors.white54 : Colors.white,
            ),
            child: widget.busy
                ? const Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: AppColors.primary,
                      ),
                    ),
                  )
                : const Icon(
                    Icons.camera_alt_rounded,
                    color: Color(0xFF0F172A),
                    size: 26,
                  ),
          ),
        ),
      ),
    );
  }
}

class _CapturedPageThumb extends StatelessWidget {
  const _CapturedPageThumb({
    required this.path,
    required this.pageNumber,
    required this.onTap,
    required this.onRemove,
  });

  final String path;
  final int pageNumber;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 62,
      height: 76,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onTap: onTap,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.85),
                  width: 1.5,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  cacheWidth: 180,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 4,
            right: 4,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: const Color(0xCC0F172A),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$pageNumber',
                  style: const TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 2,
            left: 2,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRemove,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: const Color(0xE6DC2626),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1),
                ),
                child: const Icon(
                  Icons.close_rounded,
                  size: 13,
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

class _DocumentFramePainter extends CustomPainter {
  const _DocumentFramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    const padX = 24.0;
    const padTop = 76.0;
    const padBottom = 24.0;
    final rect = Rect.fromLTRB(
      padX,
      padTop,
      size.width - padX,
      size.height - padBottom,
    );
    if (rect.width <= 40 || rect.height <= 40) return;

    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..strokeWidth = 0.8;

    // Subtle 3x3 alignment grid
    for (var i = 1; i <= 2; i++) {
      final dx = rect.left + rect.width * (i / 3);
      final dy = rect.top + rect.height * (i / 3);
      canvas.drawLine(Offset(dx, rect.top), Offset(dx, rect.bottom), gridPaint);
      canvas.drawLine(Offset(rect.left, dy), Offset(rect.right, dy), gridPaint);
    }

    // Crisp corner brackets
    final cornerPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    const len = 22.0;
    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(rect.left, rect.top + len)
        ..lineTo(rect.left, rect.top)
        ..lineTo(rect.left + len, rect.top),
      cornerPaint,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(rect.right - len, rect.top)
        ..lineTo(rect.right, rect.top)
        ..lineTo(rect.right, rect.top + len),
      cornerPaint,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(rect.left, rect.bottom - len)
        ..lineTo(rect.left, rect.bottom)
        ..lineTo(rect.left + len, rect.bottom),
      cornerPaint,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(rect.right - len, rect.bottom)
        ..lineTo(rect.right, rect.bottom)
        ..lineTo(rect.right, rect.bottom - len),
      cornerPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
