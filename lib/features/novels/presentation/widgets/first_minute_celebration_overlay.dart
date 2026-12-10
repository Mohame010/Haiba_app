import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Floating, non-blocking 3-second birthday-style celebration shown after the
/// user completes their first minute of listening in a novel or poem.
class FirstMinuteCelebrationOverlay extends StatefulWidget {
  const FirstMinuteCelebrationOverlay({
    super.key,
    required this.onCompleted,
    this.duration = const Duration(seconds: 5),
    this.message = 'عمرك بقي دقيقه علي هيبة اكيد عمرك الحقيقي ابتدي دلوقتي',
  });

  final VoidCallback onCompleted;
  final Duration duration;
  final String message;

  @override
  State<FirstMinuteCelebrationOverlay> createState() =>
      _FirstMinuteCelebrationOverlayState();
}

class _FirstMinuteCelebrationOverlayState
    extends State<FirstMinuteCelebrationOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_ConfettiPiece> _pieces;

  @override
  void initState() {
    super.initState();
    final rng = math.Random(42);
    const palette = [
      Color(0xFF8B5CF6),
      Color(0xFFEC4899),
      Color(0xFFF59E0B),
      Color(0xFF10B981),
      Color(0xFF3B82F6),
      Color(0xFFF43F5E),
    ];
    _pieces = List.generate(36, (i) {
      return _ConfettiPiece(
        xFraction: rng.nextDouble(),
        startY: -0.05 - rng.nextDouble() * 0.25,
        speedY: 0.65 + rng.nextDouble() * 0.7,
        driftX: (rng.nextDouble() - 0.5) * 0.18,
        size: 6 + rng.nextDouble() * 7,
        rotationSpeed: (rng.nextDouble() - 0.5) * 8,
        color: palette[i % palette.length],
        isCircle: i % 3 == 0,
      );
    });

    _controller = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          widget.onCompleted();
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          final fadeIn = (t / 0.14).clamp(0.0, 1.0);
          final fadeOut = t > 0.82
              ? (1.0 - ((t - 0.82) / 0.18)).clamp(0.0, 1.0)
              : 1.0;
          final opacity = fadeIn * fadeOut;
          final scale = t < 0.18
              ? Curves.elasticOut.transform((t / 0.18).clamp(0.0, 1.0))
              : 1.0;

          return Opacity(
            opacity: opacity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _ConfettiPainter(progress: t, pieces: _pieces),
                ),
                Align(
                  alignment: const Alignment(0, -0.58),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Transform.scale(
                      scale: scale,
                      child: Directionality(
                        textDirection: TextDirection.rtl,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 360),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                              colors: [
                                const Color(0xFF4C1D95).withValues(alpha: .84),
                                const Color(0xFF6D28D9).withValues(alpha: .84),
                                const Color(0xFFDB2777).withValues(alpha: .82),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: .42),
                              width: 1.4,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(
                                  0xFF6D28D9,
                                ).withValues(alpha: .28),
                                blurRadius: 22,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: .2),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.cake_rounded,
                                  color: Color(0xFFFDE68A),
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Flexible(
                                child: Text(
                                  widget.message,
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontFamily: 'IBM',
                                    fontSize: 14,
                                    height: 1.45,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.celebration_rounded,
                                color: Color(0xFFFDE68A),
                                size: 22,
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
          );
        },
      ),
    );
  }
}

class _ConfettiPiece {
  const _ConfettiPiece({
    required this.xFraction,
    required this.startY,
    required this.speedY,
    required this.driftX,
    required this.size,
    required this.rotationSpeed,
    required this.color,
    required this.isCircle,
  });

  final double xFraction;
  final double startY;
  final double speedY;
  final double driftX;
  final double size;
  final double rotationSpeed;
  final Color color;
  final bool isCircle;
}

class _ConfettiPainter extends CustomPainter {
  const _ConfettiPainter({required this.progress, required this.pieces});

  final double progress;
  final List<_ConfettiPiece> pieces;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (final piece in pieces) {
      final y = (piece.startY + piece.speedY * progress) * size.height;
      if (y < -20 || y > size.height + 20) continue;
      final x =
          (piece.xFraction +
              piece.driftX * progress +
              math.sin(progress * math.pi * 3 + piece.xFraction * 10) * 0.025) *
          size.width;
      paint.color = piece.color.withValues(alpha: .88);

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(progress * piece.rotationSpeed);
      if (piece.isCircle) {
        canvas.drawCircle(Offset.zero, piece.size * 0.45, paint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: piece.size,
              height: piece.size * 0.55,
            ),
            const Radius.circular(2),
          ),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
