import 'dart:math';

import 'package:flutter/material.dart';

/// Corner radii of the app.
abstract final class AppRadii {
  /// Buttons, fields and segmented controls.
  static const double control = 16;

  /// Cards, list groups, tiles and the FAB.
  static const double card = 18;

  static const controlBorder = BorderRadius.all(Radius.circular(control));
  static const cardBorder = BorderRadius.all(Radius.circular(card));
}

/// A line around a filled field. Unlike an [OutlineInputBorder] it is no outline
/// to Material, which then keeps the floating label inside the field.
class FilledFieldBorder extends InputBorder {
  final BorderRadius borderRadius;

  const FilledFieldBorder({super.borderSide, this.borderRadius = AppRadii.controlBorder});

  @override
  bool get isOutline => false;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(borderSide.width);

  @override
  FilledFieldBorder copyWith({BorderSide? borderSide, BorderRadius? borderRadius}) =>
      FilledFieldBorder(
        borderSide: borderSide ?? this.borderSide,
        borderRadius: borderRadius ?? this.borderRadius,
      );

  @override
  FilledFieldBorder scale(double t) =>
      FilledFieldBorder(borderSide: borderSide.scale(t), borderRadius: borderRadius * t);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) =>
      a is FilledFieldBorder ? _between(a, this, t) : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) =>
      b is FilledFieldBorder ? _between(this, b, t) : super.lerpTo(b, t);

  static FilledFieldBorder _between(FilledFieldBorder a, FilledFieldBorder b, double t) =>
      FilledFieldBorder(
        borderSide: BorderSide.lerp(a.borderSide, b.borderSide, t),
        borderRadius: BorderRadius.lerp(a.borderRadius, b.borderRadius, t)!,
      );

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(borderRadius.toRRect(rect).deflate(borderSide.width));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(borderRadius.toRRect(rect));

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) {
    final line = borderRadius.toRRect(rect).deflate(borderSide.width / 2);
    canvas.drawRRect(line, borderSide.toPaint());
  }

  @override
  bool operator ==(Object other) =>
      other is FilledFieldBorder &&
      other.borderSide == borderSide &&
      other.borderRadius == borderRadius;

  @override
  int get hashCode => Object.hash(borderSide, borderRadius);
}

/// The app's strong titles, on the text theme's `titleLarge` for pages and on
/// `headlineMedium` and `headlineSmall` for sheets.
abstract final class AppTitles {
  static const double page = 22;
  static const double sheet = 29;
  static const double longSheet = 23;

  static const _longestLargeSheetTitle = 16;

  static TextTheme strengthen(TextTheme textTheme) => textTheme.copyWith(
        titleLarge: _bold(textTheme.titleLarge, page),
        headlineMedium: _bold(textTheme.headlineMedium, sheet),
        headlineSmall: _bold(textTheme.headlineSmall, longSheet),
      );

  /// The style for [title] on top of a sheet. A long title is set smaller.
  static TextStyle? ofSheet(BuildContext context, String title) {
    final textTheme = Theme.of(context).textTheme;
    final isLong = title.characters.length > _longestLargeSheetTitle;
    return isLong ? textTheme.headlineSmall : textTheme.headlineMedium;
  }

  static TextStyle? _bold(TextStyle? style, double size) =>
      style?.copyWith(fontSize: size, fontWeight: FontWeight.w700);
}

/// Material's look of a disabled button: its fill and its content are the text
/// color at these opacities.
abstract final class AppDisabled {
  static const double fill = 0.12;
  static const double content = 0.38;
}

/// The mark of a control the keyboard is on. It lies around the control without
/// taking space, and leaves see-through controls see-through.
BoxDecoration focusRing(Color color, BorderRadius borderRadius) => BoxDecoration(
      borderRadius: borderRadius,
      border: Border.all(color: color, width: 2, strokeAlign: BorderSide.strokeAlignOutside),
    );

/// The tinted surfaces of the app.
///
/// The page is the accent, all others are the scheme's `secondaryContainer`,
/// under a layer of white in light mode and of black in dark mode.
@immutable
class AppSurfaces {
  final Color page;
  final Color card;
  final Color sheet;

  /// Fields, tracks and icon badges. Stands out from every other surface.
  final Color inset;

  const AppSurfaces._({
    required this.page,
    required this.card,
    required this.sheet,
    required this.inset,
  });

  factory AppSurfaces.of(ColorScheme scheme) {
    final container = scheme.secondaryContainer;
    final isLight = scheme.brightness == Brightness.light;
    return AppSurfaces._(
      page: scheme.surface,
      card: isLight ? _whitened(container, 0.3) : _blackened(container, 0.6),
      sheet: isLight ? _whitened(container, 0.6) : _blackened(container, 0.3),
      inset: container,
    );
  }

  /// A dark accent gets more white, or the cards would not stand out from it.
  static Color pageFor(Color accent, Brightness brightness) {
    if (brightness == Brightness.dark) return _blackened(accent, 0.92);
    final darkness = 1 - (0.2126 * accent.r + 0.7152 * accent.g + 0.0722 * accent.b);
    final accentShare = min(0.09, _maxPageDarkening / darkness);
    return _whitened(accent, 1 - accentShare);
  }

  static const _maxPageDarkening = 0.042;

  static Color _whitened(Color color, double opacity) =>
      Color.alphaBlend(Colors.white.withValues(alpha: opacity), color);

  static Color _blackened(Color color, double opacity) =>
      Color.alphaBlend(Colors.black.withValues(alpha: opacity), color);
}
