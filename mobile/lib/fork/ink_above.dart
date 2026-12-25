import 'package:flutter/material.dart';

/// Shows the ink of a tap above [child], which would hide it because it is opaque.
/// Controls within [child] get no taps.
///
/// The caller names the tap for a screen reader, which else finds one without a name
/// beside [child]: with a [MergeSemantics] around both, or a [Semantics] with a label.
class InkAbove extends StatelessWidget {
  /// Of a press, twice: once for the spreading ripple, once for the shape.
  static const inkOpacity = 0.12;

  /// Those of [child].
  final BorderRadius borderRadius;

  /// Room around [child] that takes taps as well, but shows no ink. Makes the
  /// target of a small [child] large enough.
  final EdgeInsets margin;

  /// For a [child] on which ink in the color of the text would not stand out.
  final Color? inkColor;

  /// Null leaves the taps to what lies behind.
  final VoidCallback? onTap;
  final ValueChanged<bool>? onHighlightChanged;

  /// False for a control that takes the keyboard focus itself.
  final bool canRequestFocus;
  final Widget child;

  const InkAbove({
    super.key,
    required this.borderRadius,
    this.margin = EdgeInsets.zero,
    this.inkColor,
    required this.onTap,
    this.onHighlightChanged,
    this.canRequestFocus = true,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // The grey of the theme is made for ink below the content and would veil it
    final ink = inkColor ??
        Theme.of(context).colorScheme.onSurface.withValues(alpha: inkOpacity);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Padding(padding: margin, child: child),
        if (onTap != null)
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: _InkWithin(
                margin: margin,
                borderRadius: borderRadius,
                overlayColor: WidgetStatePropertyAll(ink),
                onTap: onTap,
                onHighlightChanged: onHighlightChanged,
                canRequestFocus: canRequestFocus,
              ),
            ),
          ),
      ],
    );
  }
}

class _InkWithin extends InkResponse {
  final EdgeInsets margin;

  const _InkWithin({
    required this.margin,
    super.borderRadius,
    super.overlayColor,
    super.onTap,
    super.onHighlightChanged,
    super.canRequestFocus,
  }) : super(containedInkWell: true, highlightShape: BoxShape.rectangle);

  @override
  RectCallback getRectCallback(RenderBox referenceBox) =>
      () => margin.deflateRect(Offset.zero & referenceBox.size);
}
