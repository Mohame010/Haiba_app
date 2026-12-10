import 'package:material_ui/material_ui.dart';

/// Compact vintage record artwork used on audiobook cards.
class AudiobookVinylArtwork extends StatefulWidget {
  const AudiobookVinylArtwork({
    super.key,
    this.coverUrl,
    this.isPlaying = true,
  });

  final String? coverUrl;
  final bool isPlaying;

  @override
  State<AudiobookVinylArtwork> createState() => _AudiobookVinylArtworkState();
}

class _AudiobookVinylArtworkState extends State<AudiobookVinylArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  @override
  void initState() {
    super.initState();
    if (widget.isPlaying) _rotation.repeat();
  }

  @override
  void didUpdateWidget(covariant AudiobookVinylArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying == widget.isPlaying) return;
    widget.isPlaying ? _rotation.repeat() : _rotation.stop();
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = constraints.biggest.shortestSide;
      final disc = side * .70;
      return DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF342317), Color(0xFF17120F), Color(0xFF6C4925)],
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              left: constraints.maxWidth * .10,
              top: constraints.maxHeight * .16,
              bottom: constraints.maxHeight * .16,
              width: constraints.maxWidth * .40,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFD3AA61), width: 2),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF8B542D), Color(0xFF3B2117)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black54,
                      blurRadius: 14,
                      offset: Offset(2, 6),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.auto_stories_rounded,
                  color: Color(0xFFFFD98B),
                  size: side * .20,
                ),
              ),
            ),
            Positioned(
              right: constraints.maxWidth * .12,
              child: AnimatedBuilder(
                animation: _rotation,
                builder: (context, _) => Transform.rotate(
                  angle: _rotation.value * 6.283185307,
                  child: Container(
                    width: disc,
                    height: disc,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const RadialGradient(
                        colors: [
                          Color(0xFF292929),
                          Color(0xFF080808),
                          Color(0xFF242424),
                        ],
                        stops: [0, .70, 1],
                      ),
                      border: Border.all(color: Colors.white24, width: 2),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: Size.square(disc),
                          painter: _VinylGroovesPainter(),
                        ),
                        ClipOval(
                          child: Container(
                            width: disc * .34,
                            height: disc * .34,
                            padding: const EdgeInsets.all(3),
                            color: const Color(0xFFD6A755),
                            child: widget.coverUrl?.isNotEmpty == true
                                ? Image.network(
                                    widget.coverUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) =>
                                        const Icon(Icons.auto_stories_rounded),
                                  )
                                : const Icon(
                                    Icons.auto_stories_rounded,
                                    color: Color(0xFF9A432F),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 4,
              right: constraints.maxWidth * .08,
              width: constraints.maxWidth * .27,
              height: constraints.maxHeight * .45,
              child: CustomPaint(
                painter: _ToneArmPainter(isPlaying: widget.isPlaying),
              ),
            ),
            Positioned(
              bottom: 7,
              right: 9,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A120D).withValues(alpha: .82),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  'كتاب صوتي',
                  style: TextStyle(
                    color: Color(0xFFFFE8B2),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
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

/// A vintage book-and-record scene for audiobook playback.
class AudiobookVinylStage extends StatefulWidget {
  const AudiobookVinylStage({
    super.key,
    required this.title,
    required this.host,
    required this.coverUrl,
    required this.isPlaying,
    required this.pageColor,
    required this.accentColor,
  });

  final String title;
  final String host;
  final String? coverUrl;
  final bool isPlaying;
  final Color pageColor;
  final Color accentColor;

  @override
  State<AudiobookVinylStage> createState() => _AudiobookVinylStageState();
}

class _AudiobookVinylStageState extends State<AudiobookVinylStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _recordRotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  @override
  void initState() {
    super.initState();
    if (widget.isPlaying) _recordRotation.repeat();
  }

  @override
  void didUpdateWidget(covariant AudiobookVinylStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying == oldWidget.isPlaying) return;
    if (widget.isPlaying) {
      _recordRotation.repeat();
    } else {
      _recordRotation.stop();
    }
  }

  @override
  void dispose() {
    _recordRotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = Size(constraints.maxWidth, constraints.maxHeight);
      final discSize = (size.shortestSide * .68).clamp(190.0, 310.0).toDouble();
      final bookWidth = (size.width * .39).clamp(118.0, 190.0).toDouble();
      final bookHeight = (size.height * .60).clamp(205.0, 340.0).toDouble();
      final dark =
          ThemeData.estimateBrightnessForColor(widget.pageColor) ==
          Brightness.dark;
      final base = widget.pageColor;
      final shadow = Color.lerp(base, Colors.black, dark ? .35 : .72)!;
      final mid = Color.lerp(base, widget.accentColor, dark ? .22 : .12)!;
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [mid, shadow, Color.lerp(shadow, widget.accentColor, .25)!],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: CustomPaint(painter: _DustAndLightPainter()),
            ),
            Align(
              alignment: const Alignment(-.55, -.08),
              child: _buildBookCover(bookWidth, bookHeight),
            ),
            Align(
              alignment: const Alignment(.34, -.02),
              child: AnimatedBuilder(
                animation: _recordRotation,
                builder: (context, _) => Transform.rotate(
                  angle: _recordRotation.value * 6.283185307,
                  child: _buildVinyl(discSize),
                ),
              ),
            ),
            Positioned(
              right: size.width * .10,
              top: size.height * .17,
              child: _buildToneArm(size),
            ),
            Positioned(top: 22, left: 22, child: _labelChip()),
            Positioned(
              left: 20,
              right: 20,
              bottom: 22,
              child: Column(
                children: [
                  Text(
                    widget.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFFFE8B2),
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                      shadows: [Shadow(color: Colors.black54, blurRadius: 12)],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.host,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFD6BD91),
                      fontSize: 13,
                      letterSpacing: .5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _buildBookCover(double width, double height) => Container(
    width: width,
    height: height,
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: Color.lerp(widget.pageColor, Colors.black, .38)!,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: const Color(0xFFD3AA61), width: 1.5),
      boxShadow: const [
        BoxShadow(color: Colors.black54, blurRadius: 28, offset: Offset(0, 16)),
      ],
    ),
    child: Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: const Color(0xFFD3AA61).withValues(alpha: .7),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(widget.pageColor, widget.accentColor, .46)!,
            Color.lerp(widget.pageColor, Colors.black, .48)!,
          ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.coverUrl?.isNotEmpty == true)
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Opacity(
                opacity: .34,
                child: Image.network(
                  widget.coverUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.auto_stories_rounded,
                  color: Color(0xFFFFD98B),
                  size: 32,
                ),
                const SizedBox(height: 12),
                Text(
                  widget.title,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFFFE8B2),
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                    shadows: [Shadow(color: Colors.black87, blurRadius: 8)],
                  ),
                ),
                const SizedBox(height: 10),
                Container(width: 30, height: 1, color: const Color(0xFFD3AA61)),
                const SizedBox(height: 8),
                Text(
                  widget.host,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFE1C99E),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 5,
            top: 0,
            bottom: 0,
            child: Container(
              width: 5,
              color: const Color(0xFF28140E).withValues(alpha: .7),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildVinyl(double size) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        colors: [
          Color.lerp(widget.pageColor, const Color(0xFF292929), .3)!,
          Color.lerp(widget.pageColor, Colors.black, .92)!,
          Color.lerp(widget.pageColor, const Color(0xFF1C1C1C), .2)!,
        ],
        stops: [0, .68, 1],
      ),
      border: Border.all(color: Colors.white.withValues(alpha: .12), width: 2),
      boxShadow: const [
        BoxShadow(color: Colors.black87, blurRadius: 30, offset: Offset(0, 15)),
      ],
    ),
    child: Stack(
      alignment: Alignment.center,
      children: [
        CustomPaint(size: Size.square(size), painter: _VinylGroovesPainter()),
        Container(
          width: size * .31,
          height: size * .31,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.accentColor,
          ),
          child: ClipOval(
            child: widget.coverUrl?.isNotEmpty == true
                ? Image.network(
                    widget.coverUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => _recordLabel(),
                  )
                : _recordLabel(),
          ),
        ),
        Container(
          width: 7,
          height: 7,
          decoration: const BoxDecoration(
            color: Color(0xFFF5D792),
            shape: BoxShape.circle,
          ),
        ),
      ],
    ),
  );

  Widget _recordLabel() => const ColoredBox(
    color: Color(0xFF9A432F),
    child: Center(
      child: Icon(Icons.auto_stories_rounded, color: Color(0xFFFFE2A1)),
    ),
  );

  Widget _buildToneArm(Size size) => AnimatedRotation(
    turns: widget.isPlaying ? .035 : 0,
    duration: const Duration(milliseconds: 650),
    curve: Curves.easeOutBack,
    alignment: Alignment.topRight,
    child: SizedBox(
      width: size.width * .28,
      height: size.height * .40,
      child: CustomPaint(painter: _ToneArmPainter(isPlaying: widget.isPlaying)),
    ),
  );

  Widget _labelChip() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: const Color(0xFF1A120D).withValues(alpha: .72),
      borderRadius: BorderRadius.circular(30),
      border: Border.all(color: const Color(0xFFD3AA61).withValues(alpha: .55)),
    ),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.album_rounded, size: 16, color: Color(0xFFFFD98B)),
        SizedBox(width: 6),
        Text(
          'كتاب صوتي',
          style: TextStyle(
            color: Color(0xFFFFE8B2),
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
      ],
    ),
  );
}

class _VinylGroovesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (
      var radius = size.width * .19;
      radius < size.width * .48;
      radius += 4
    ) {
      canvas.drawCircle(center, radius, paint);
    }
    final shine = Paint()
      ..shader = SweepGradient(
        colors: [
          Colors.transparent,
          Colors.white.withValues(alpha: .12),
          Colors.transparent,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawArc(Offset.zero & size, -.8, .8, true, shine);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ToneArmPainter extends CustomPainter {
  const _ToneArmPainter({required this.isPlaying});
  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = Offset(size.width * .74, size.height * .10);
    final needle = Offset(
      size.width * (isPlaying ? .30 : .14),
      size.height * .84,
    );
    final arm = Paint()
      ..color = const Color(0xFFD6D0C4)
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(pivot, 13, Paint()..color = const Color(0xFFB78B47));
    canvas.drawCircle(pivot, 7, Paint()..color = const Color(0xFF28231D));
    canvas.drawLine(pivot, needle, arm);
    canvas.drawLine(needle, needle + const Offset(-8, 9), arm..strokeWidth = 3);
    canvas.drawCircle(
      needle + const Offset(-8, 9),
      4,
      Paint()..color = const Color(0xFFFFD98B),
    );
  }

  @override
  bool shouldRepaint(covariant _ToneArmPainter oldDelegate) =>
      oldDelegate.isPlaying != isPlaying;
}

class _DustAndLightPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final glow = Paint()
      ..shader =
          RadialGradient(
            colors: [
              const Color(0xFFFFD88A).withValues(alpha: .16),
              Colors.transparent,
            ],
          ).createShader(
            Rect.fromCircle(
              center: Offset(size.width * .55, size.height * .42),
              radius: size.shortestSide * .62,
            ),
          );
    canvas.drawRect(Offset.zero & size, glow);
  }

  @override
  bool shouldRepaint(covariant _DustAndLightPainter oldDelegate) => false;
}
