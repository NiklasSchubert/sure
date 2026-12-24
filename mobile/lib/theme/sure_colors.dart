import 'package:flutter/material.dart';

import '../fork/accent_scheme.dart';
import 'sure_tokens.dart';

/// Exposes the full Sure design-system palette to widgets in a brightness-aware
/// way. The generated [SureTokenPalette] carries semantic colors (success,
/// destructive, textSubdued, …) that the base [ColorScheme] does not, so without
/// this extension widgets have to branch on `Theme.of(context).brightness` and
/// pick a color by hand. Registering the
/// active palette here lets them resolve the correct token via
/// `SureColors.of(context).palette.success` instead.
@immutable
class SureColors extends ThemeExtension<SureColors> {
  const SureColors(this.palette);

  final SureTokenPalette palette;

  /// The active palette for [context]. Derived from the color scheme
  /// if the extension is missing (e.g. a widget built outside [SureTheme] in a
  /// test).
  static SureColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<SureColors>() ??
        SureColors(paletteFromScheme(theme.colorScheme));
  }

  @override
  SureColors copyWith({SureTokenPalette? palette}) {
    return SureColors(palette ?? this.palette);
  }

  @override
  SureColors lerp(ThemeExtension<SureColors>? other, double t) {
    // Design tokens are a discrete light/dark pair; a mid-transition blend of
    // every semantic color is not meaningful, so swap at the midpoint.
    if (other is! SureColors) {
      return this;
    }
    return t < 0.5 ? this : other;
  }
}
