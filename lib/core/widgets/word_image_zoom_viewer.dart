import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../features/core/theme/app_colors.dart';

class WordImageZoomViewer extends StatefulWidget {
  const WordImageZoomViewer({
    super.key,
    required this.word,
    this.imageFile,
    this.imageUrl,
    this.subtitle,
  });

  final String word;
  final File? imageFile;
  final String? imageUrl;
  final String? subtitle;

  static Future<void> open(
    BuildContext context, {
    required String word,
    File? imageFile,
    String? imageUrl,
    String? subtitle,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => WordImageZoomViewer(
        word: word,
        imageFile: imageFile,
        imageUrl: imageUrl,
        subtitle: subtitle,
      ),
    ),
  );

  @override
  State<WordImageZoomViewer> createState() => _WordImageZoomViewerState();
}

class _WordImageZoomViewerState extends State<WordImageZoomViewer> {
  final _transformationController = TransformationController();
  double _currentScale = 1;

  @override
  void initState() {
    super.initState();
    _transformationController.addListener(_syncScale);
  }

  @override
  void dispose() {
    _transformationController.removeListener(_syncScale);
    _transformationController.dispose();
    super.dispose();
  }

  void _syncScale() {
    final next = _transformationController.value.getMaxScaleOnAxis();
    if ((next - _currentScale).abs() > 0.05 && mounted) {
      setState(() => _currentScale = next);
    }
  }

  void _setScale(double scale) {
    final nextScale = scale.clamp(1.0, 5.0);
    _transformationController.value = Matrix4.diagonal3Values(
      nextScale,
      nextScale,
      1,
    );
  }

  void _changeScale(double amount) => _setScale(_currentScale + amount);

  void _toggleDoubleTapZoom() => _setScale(_currentScale > 1.2 ? 1.0 : 2.5);

  Widget _buildImage() {
    if (widget.imageFile != null && widget.imageFile!.existsSync()) {
      return Image.file(
        widget.imageFile!,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => _brokenImage(),
      );
    }
    final url = widget.imageUrl?.trim() ?? '';
    if (url.isNotEmpty) {
      return Image.network(
        url,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        loadingBuilder: (context, child, progress) => progress == null
            ? child
            : const Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
        errorBuilder: (_, _, _) => _brokenImage(),
      );
    }
    return _brokenImage();
  }

  Widget _brokenImage() => const Center(
    child: Icon(
      Icons.broken_image_outlined,
      color: Colors.white54,
      size: 56,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final subtitle = widget.subtitle?.trim() ?? '';
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.word,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                fontFamily: 'IBM',
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (subtitle.isNotEmpty)
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 12,
                  color: Colors.white70,
                ),
              ),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onDoubleTap: _toggleDoubleTapZoom,
                child: InteractiveViewer(
                  transformationController: _transformationController,
                  minScale: 1,
                  maxScale: 5,
                  boundaryMargin: const EdgeInsets.all(80),
                  child: Center(
                    child: Container(
                      margin: const EdgeInsets.all(16),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: _buildImage(),
                    ),
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              start: 0,
              end: 0,
              bottom: 20,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xCC1D1D24),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: .16),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'تصغير',
                        onPressed: () => _changeScale(-.5),
                        color: Colors.white,
                        icon: const Icon(Icons.remove_rounded),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '${(_currentScale * 100).round()}%',
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'الحجم الطبيعي',
                        onPressed: () => _setScale(1),
                        color: AppColors.primary,
                        icon: const Icon(Icons.center_focus_strong_rounded),
                      ),
                      IconButton(
                        tooltip: 'تكبير',
                        onPressed: () => _changeScale(.5),
                        color: Colors.white,
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
