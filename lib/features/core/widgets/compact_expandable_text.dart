import 'dart:math' as math;

import 'package:flutter/painting.dart' as flutter_painting;
import 'package:material_ui/material_ui.dart';

class CompactExpandableText extends StatelessWidget {
  const CompactExpandableText({
    super.key,
    required this.text,
    required this.style,
    required this.actionColor,
    required this.expanded,
    required this.onToggleExpanded,
    this.textDirection = TextDirection.rtl,
    this.textAlign = TextAlign.right,
  });

  final String text;
  final TextStyle style;
  final Color actionColor;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final TextDirection textDirection;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final textScaler = MediaQuery.textScalerOf(context);
      final originalPainter = _createPainter(
        text,
        style,
        textDirection,
        textScaler,
      )..layout(maxWidth: constraints.maxWidth);
      final needsExpansion = originalPainter.didExceedMaxLines;
      final baseFontSize = style.fontSize ?? 14;
      var compactFontSize = baseFontSize;

      if (needsExpansion) {
        final minimumFontSize = math.max(12.0, baseFontSize * .78);
        for (
          var candidate = baseFontSize - 1;
          candidate >= minimumFontSize;
          candidate -= 1
        ) {
          final painter = _createPainter(
            text,
            style.copyWith(fontSize: candidate),
            textDirection,
            textScaler,
          )..layout(maxWidth: constraints.maxWidth);
          compactFontSize = candidate;
          if (!painter.didExceedMaxLines) break;
        }
      }

      return Directionality(
        textDirection: textDirection,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              text,
              textAlign: textAlign,
              maxLines: expanded ? null : 3,
              overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
              style: style.copyWith(fontSize: compactFontSize),
            ),
            if (needsExpansion)
              Align(
                alignment: textDirection == TextDirection.rtl
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: TextButton(
                  onPressed: onToggleExpanded,
                  style: TextButton.styleFrom(
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    expanded ? 'عرض أقل' : 'عرض المزيد',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: actionColor,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );

  flutter_painting.TextPainter _createPainter(
    String text,
    TextStyle style,
    TextDirection direction,
    TextScaler textScaler,
  ) => flutter_painting.TextPainter(
    text: TextSpan(text: text, style: style),
    textScaler: textScaler,
    maxLines: 3,
  )..textDirection = direction;
}
