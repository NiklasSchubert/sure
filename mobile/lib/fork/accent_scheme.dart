import 'package:flutter/material.dart';

import '../theme/sure_tokens.dart';
import 'app_look.dart';

/// A wallpaper without color. Material would make up a hue for it.
const _greySaturation = 0.08;

ColorScheme schemeFromAccent(Color accent, Brightness brightness) {
  final isGrey = HSLColor.fromColor(accent).saturation < _greySaturation;
  final seeded = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
    dynamicSchemeVariant:
        isGrey ? DynamicSchemeVariant.monochrome : DynamicSchemeVariant.tonalSpot,
  );
  final surfaces = AppSurfaces.of(
    seeded.copyWith(surface: AppSurfaces.pageFor(accent, brightness)),
  );
  final isLight = brightness == Brightness.light;
  final signals = isLight ? _Signals.light : _Signals.dark;

  return seeded.copyWith(
    surface: surfaces.page,
    surfaceContainerLowest: Color.lerp(surfaces.page, surfaces.card, 0.5),
    surfaceContainerLow: isLight ? surfaces.sheet : surfaces.card,
    surfaceContainer: Color.lerp(surfaces.card, surfaces.sheet, 0.5),
    surfaceContainerHigh: isLight ? surfaces.card : surfaces.sheet,
    surfaceContainerHighest: Color.lerp(
      isLight ? surfaces.card : surfaces.sheet,
      surfaces.inset,
      0.5,
    ),
    // Material's own surface tint would color the tinted surfaces twice
    surfaceTint: Colors.transparent,
    error: signals.destructive,
  );
}

/// The colors Sure's widgets read.
SureTokenPalette paletteFromScheme(ColorScheme scheme) {
  final surfaces = AppSurfaces.of(scheme);
  final isLight = scheme.brightness == Brightness.light;
  final signals = isLight ? _Signals.light : _Signals.dark;

  Color pressed(Color color, Color foreground) =>
      Color.alphaBlend(foreground.withValues(alpha: 0.12), color);

  return SureTokenPalette(
    surface: surfaces.page,
    surfaceHover: surfaces.inset,
    surfaceInset: surfaces.inset,
    surfaceInsetHover: pressed(surfaces.inset, scheme.onSurface),
    container: surfaces.card,
    containerHover: pressed(surfaces.card, scheme.onSurface),
    containerInset: surfaces.inset,
    containerInsetHover: pressed(surfaces.inset, scheme.onSurface),
    success: signals.success,
    warning: signals.warning,
    destructive: signals.destructive,
    destructiveSubtle: scheme.errorContainer,
    info: scheme.primary,
    link: scheme.primary,
    shadow: Colors.transparent,
    focusRing: scheme.primary.withValues(alpha: 0.5),
    bgInverse: scheme.inverseSurface,
    textPrimary: scheme.onSurface,
    textInverse: scheme.onPrimary,
    textSecondary: scheme.onSurfaceVariant,
    // The outline alone is too faint for text on the tinted surfaces
    textSubdued: Color.lerp(scheme.onSurfaceVariant, scheme.outline, isLight ? 0.4 : 0.25)!,
    borderPrimary: scheme.outline,
    borderSecondary: scheme.outlineVariant,
    borderSubdued: scheme.outlineVariant.withValues(alpha: 0.5),
    buttonPrimary: scheme.primary,
    buttonPrimaryHover: pressed(scheme.primary, scheme.onPrimary),
    buttonDestructive: signals.destructive,
    buttonDestructiveHover: pressed(signals.destructive, scheme.onPrimary),
    shadowXs: const [],
    shadowSm: const [],
    shadowMd: const [],
    shadowLg: const [],
    shadowXl: const [],
  );
}

/// Colors with a meaning. They stay the same with every accent.
class _Signals {
  final Color success;
  final Color warning;
  final Color destructive;

  const _Signals({required this.success, required this.warning, required this.destructive});

  static const light = _Signals(
    success: Color(0xFF00673A),
    warning: Color(0xFF8A4600),
    destructive: Color(0xFFB3191F),
  );

  static const dark = _Signals(
    success: Color(0xFF55D98D),
    warning: Color(0xFFFDB750),
    destructive: Color(0xFFFF9D95),
  );
}
