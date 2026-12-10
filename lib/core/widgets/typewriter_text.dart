import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Displays [text] with a smooth typewriter reveal animation.
/// When [animate] is false, the full text is shown immediately without
/// restarting on widget rebuilds (e.g., during ListView scrolling).
class TypewriterText extends StatefulWidget {
  const TypewriterText({
    super.key,
    required this.text,
    this.style,
    this.textAlign = TextAlign.right,
    this.textDirection = TextDirection.rtl,
    this.stepDuration = const Duration(milliseconds: 14),
    this.charsPerTick = 3,
    this.animate = true,
    this.onCompleted,
  });

  final String text;
  final TextStyle? style;
  final TextAlign textAlign;
  final TextDirection textDirection;
  final Duration stepDuration;
  final int charsPerTick;
  final bool animate;
  final VoidCallback? onCompleted;

  @override
  State<TypewriterText> createState() => _TypewriterTextState();
}

class _TypewriterTextState extends State<TypewriterText> {
  Timer? _timer;
  int _visibleLength = 0;

  @override
  void initState() {
    super.initState();
    _startAnimation();
  }

  @override
  void didUpdateWidget(covariant TypewriterText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        (oldWidget.animate != widget.animate && !widget.animate)) {
      _startAnimation();
    }
  }

  void _startAnimation() {
    _timer?.cancel();
    if (!widget.animate || widget.text.isEmpty) {
      _visibleLength = widget.text.length;
      return;
    }
    _visibleLength = 0;
    _timer = Timer.periodic(widget.stepDuration, (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _visibleLength = (_visibleLength + widget.charsPerTick).clamp(
          0,
          widget.text.length,
        );
      });
      if (_visibleLength >= widget.text.length) {
        timer.cancel();
        widget.onCompleted?.call();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = widget.animate
        ? widget.text.substring(0, _visibleLength.clamp(0, widget.text.length))
        : widget.text;
    return SelectableText(
      shown,
      textAlign: widget.textAlign,
      textDirection: widget.textDirection,
      style: widget.style,
    );
  }
}
