import 'package:flutter/widgets.dart';

/// How wide [text] is on one line in the text size of the phone, to choose a layout
/// that has room for it.
double widthOnOneLine(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
