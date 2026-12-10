import 'package:material_ui/material_ui.dart';

import '../../features/core/theme/app_colors.dart';

/// A floating overlay card that can be dragged anywhere on the screen
/// and resized (width & height) by the user, with quick +/- size controls.
class DraggableResizableCard extends StatefulWidget {
  const DraggableResizableCard({
    super.key,
    required this.child,
    this.initialLeft,
    this.initialTop,
    this.initialWidth = 330,
    this.initialMaxHeight = 430,
    this.minWidth = 240,
    this.maxWidth = 440,
    this.minHeight = 200,
    this.maxHeightLimit = 640,
    this.onClose,
    this.title,
  });

  final Widget child;
  final double? initialLeft;
  final double? initialTop;
  final double initialWidth;
  final double initialMaxHeight;
  final double minWidth;
  final double maxWidth;
  final double minHeight;
  final double maxHeightLimit;
  final VoidCallback? onClose;
  final String? title;

  @override
  State<DraggableResizableCard> createState() => _DraggableResizableCardState();
}

class _DraggableResizableCardState extends State<DraggableResizableCard> {
  late double _left;
  late double _top;
  late double _width;
  late double _maxHeight;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final size = MediaQuery.sizeOf(context);
      _width = widget.initialWidth.clamp(
        widget.minWidth,
        (size.width - 20).clamp(widget.minWidth, widget.maxWidth),
      );
      _maxHeight = widget.initialMaxHeight.clamp(
        widget.minHeight,
        (size.height * 0.82).clamp(widget.minHeight, widget.maxHeightLimit),
      );
      _left = (widget.initialLeft ?? (size.width - _width) / 2).clamp(
        8.0,
        (size.width - _width - 8).clamp(8.0, size.width),
      );
      _top = (widget.initialTop ?? (size.height - _maxHeight) / 2).clamp(
        40.0,
        (size.height - 200).clamp(40.0, size.height),
      );
      _initialized = true;
    }
  }

  void _stepScale(double deltaW, double deltaH) {
    final size = MediaQuery.sizeOf(context);
    setState(() {
      _width = (_width + deltaW).clamp(
        widget.minWidth,
        (size.width - 16).clamp(widget.minWidth, widget.maxWidth),
      );
      _maxHeight = (_maxHeight + deltaH).clamp(
        widget.minHeight,
        (size.height * 0.85).clamp(widget.minHeight, widget.maxHeightLimit),
      );
      _left = _left.clamp(8.0, (size.width - _width - 8).clamp(8.0, size.width));
      _top = _top.clamp(36.0, (size.height - 140).clamp(36.0, size.height));
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final maxW = (size.width - 16).clamp(widget.minWidth, widget.maxWidth);
    final maxH = (size.height * 0.85).clamp(
      widget.minHeight,
      widget.maxHeightLimit,
    );

    return Positioned(
      left: _left,
      top: _top,
      width: _width,
      child: Material(
        color: Colors.transparent,
        child: Container(
          constraints: BoxConstraints(
            minHeight: widget.minHeight,
            maxHeight: _maxHeight,
          ),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.98),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFFE2E8F0),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.16),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag & resize header bar
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (details) {
                  setState(() {
                    _left = (_left + details.delta.dx).clamp(
                      8.0,
                      (size.width - _width - 8).clamp(8.0, size.width),
                    );
                    _top = (_top + details.delta.dy).clamp(
                      36.0,
                      (size.height - 140).clamp(36.0, size.height),
                    );
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(20),
                    ),
                    border: Border(
                      bottom: BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.drag_indicator_rounded,
                        size: 18,
                        color: Color(0xFF94A3B8),
                      ),
                      if (widget.title != null) ...[
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            widget.title!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ] else
                        const Spacer(),
                      // Shrink button
                      _MiniHeaderButton(
                        tooltip: 'تصغير النافذة',
                        icon: Icons.remove_rounded,
                        onTap: () => _stepScale(-24, -40),
                      ),
                      const SizedBox(width: 4),
                      // Expand button
                      _MiniHeaderButton(
                        tooltip: 'تكبير النافذة',
                        icon: Icons.add_rounded,
                        onTap: () => _stepScale(24, 40),
                      ),
                      if (widget.onClose != null) ...[
                        const SizedBox(width: 6),
                        _MiniHeaderButton(
                          tooltip: 'إغلاق',
                          icon: Icons.close_rounded,
                          onTap: widget.onClose!,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              // Scrollable body
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                  child: widget.child,
                ),
              ),
              // Bottom-right corner resize handle
              Align(
                alignment: Alignment.bottomRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (details) {
                    setState(() {
                      _width = (_width + details.delta.dx).clamp(
                        widget.minWidth,
                        maxW,
                      );
                      _maxHeight = (_maxHeight + details.delta.dy).clamp(
                        widget.minHeight,
                        maxH,
                      );
                    });
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 2, 10, 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'اسحب لتغيير الحجم',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 9.5,
                            color: AppColors.textSecondary.withValues(
                              alpha: 0.7,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.open_in_full_rounded,
                          size: 13,
                          color: Color(0xFF94A3B8),
                        ),
                      ],
                    ),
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

class _MiniHeaderButton extends StatelessWidget {
  const _MiniHeaderButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Icon(icon, size: 15, color: const Color(0xFF475569)),
      ),
    ),
  );
}
