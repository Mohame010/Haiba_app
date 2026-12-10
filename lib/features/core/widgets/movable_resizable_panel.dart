import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class MovableResizablePanel extends StatefulWidget {
  const MovableResizablePanel({
    super.key,
    required this.initialPosition,
    required this.initialSize,
    required this.minSize,
    required this.child,
  });

  final Offset initialPosition;
  final Size initialSize;
  final Size minSize;
  final Widget child;

  @override
  State<MovableResizablePanel> createState() => _MovableResizablePanelState();
}

class _MovableResizablePanelState extends State<MovableResizablePanel> {
  late Offset _position;
  late Size _size;

  @override
  void initState() {
    super.initState();
    _position = widget.initialPosition;
    _size = widget.initialSize;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final maxHeight = constraints.maxHeight;
        final minWidth = math.min(widget.minSize.width, maxWidth);
        final minHeight = math.min(widget.minSize.height, maxHeight);
        final width = _size.width.clamp(minWidth, maxWidth).toDouble();
        final height = _size.height.clamp(minHeight, maxHeight).toDouble();
        final maxLeft = math.max(0.0, maxWidth - width);
        final maxTop = math.max(0.0, maxHeight - height);
        final left = _position.dx.clamp(0.0, maxLeft).toDouble();
        final top = _position.dy.clamp(0.0, maxTop).toDouble();

        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: width,
              height: height,
              child: GestureDetector(
                onTap: () {},
                child: Material(
                  color: Colors.transparent,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Column(
                          children: [
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onPanUpdate: (details) {
                                setState(() {
                                  _position = Offset(
                                    (left + details.delta.dx)
                                        .clamp(0.0, maxLeft)
                                        .toDouble(),
                                    (top + details.delta.dy)
                                        .clamp(0.0, maxTop)
                                        .toDouble(),
                                  );
                                });
                              },
                              child: Container(
                                height: 28,
                                alignment: Alignment.center,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.drag_indicator_rounded,
                                      size: 16,
                                      color: Color(0xFF64748B),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'اسحب لتحريك النافذة',
                                      style: TextStyle(
                                        fontFamily: 'IBM',
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.blueGrey.shade600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 30),
                                child: SizedBox.expand(child: widget.child),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanUpdate: (details) {
                            setState(() {
                              _size = Size(
                                (width + details.delta.dx)
                                    .clamp(minWidth, maxWidth)
                                    .toDouble(),
                                (height + details.delta.dy)
                                    .clamp(minHeight, maxHeight)
                                    .toDouble(),
                              );
                            });
                          },
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.96),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xFFCBD5E1),
                              ),
                            ),
                            child: const Icon(
                              Icons.open_in_full_rounded,
                              size: 14,
                              color: Color(0xFF64748B),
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
        );
      },
    );
  }
}
