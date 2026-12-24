import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/app_accent.dart';
import 'package:sure_mobile/fork/app_look.dart';
import 'package:sure_mobile/theme/sure_colors.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/contrast.dart';

const _readable = 4.5;

void main() {
  final accents = {
    for (final accent in AppAccent.values) accent.name: accent.color,
    'grey wallpaper': const Color(0xFF5E5E5E),
    'black wallpaper': const Color(0xFF000000),
  };

  for (final brightness in Brightness.values) {
    for (final MapEntry(key: name, value: accent) in accents.entries) {
      group('$name, ${brightness.name}', () {
        final theme = SureTheme.fromAccent(accent, brightness);
        final scheme = theme.colorScheme;
        final palette = theme.extension<SureColors>()!.palette;
        final surfaces = AppSurfaces.of(scheme);

        test('text is readable on every surface', () {
          final backgrounds = {
            'page': surfaces.page,
            'card': surfaces.card,
            'sheet': surfaces.sheet,
            'inset': surfaces.inset,
            'surfaceContainerLowest': scheme.surfaceContainerLowest,
            'surfaceContainerLow': scheme.surfaceContainerLow,
            'surfaceContainer': scheme.surfaceContainer,
            'surfaceContainerHigh': scheme.surfaceContainerHigh,
            'surfaceContainerHighest': scheme.surfaceContainerHighest,
          };
          final texts = {
            'textPrimary': palette.textPrimary,
            'textSecondary': palette.textSecondary,
            'textSubdued': palette.textSubdued,
            'link': palette.link,
            'success': palette.success,
            'warning': palette.warning,
            'destructive': palette.destructive,
          };
          for (final background in backgrounds.entries) {
            for (final text in texts.entries) {
              expect(
                contrast(text.value, background.value),
                greaterThanOrEqualTo(_readable),
                reason: '${text.key} on ${background.key}',
              );
            }
          }
        });

        test('text is readable on filled controls', () {
          final pairs = {
            'primary': (palette.textInverse, palette.buttonPrimary),
            'primary pressed': (palette.textInverse, palette.buttonPrimaryHover),
            'destructive': (palette.textInverse, palette.buttonDestructive),
            'destructive pressed': (palette.textInverse, palette.buttonDestructiveHover),
            'inverse': (palette.textInverse, palette.bgInverse),
            'error': (scheme.onError, scheme.error),
            'error container': (scheme.onErrorContainer, scheme.errorContainer),
            'primary container': (scheme.onPrimaryContainer, scheme.primaryContainer),
          };
          for (final MapEntry(:key, value: (text, fill)) in pairs.entries) {
            expect(contrast(text, fill), greaterThanOrEqualTo(_readable), reason: key);
          }
        });

        test('surfaces that touch stand out from each other', () {
          final pairs = {
            'page and card': (surfaces.page, surfaces.card),
            'card and inset': (surfaces.card, surfaces.inset),
            'sheet and inset': (surfaces.sheet, surfaces.inset),
          };
          for (final MapEntry(:key, value: (one, other)) in pairs.entries) {
            expect(contrast(one, other), greaterThanOrEqualTo(visibleSurface), reason: key);
          }
        });
      });
    }
  }

  test('a grey wallpaper gives a grey app', () {
    final primary = SureTheme.fromAccent(const Color(0xFF5E5E5E), Brightness.dark).colorScheme.primary;
    expect(HSLColor.fromColor(primary).saturation, lessThan(0.05));
  });

  test('success, warning and destructive do not follow the accent', () {
    for (final brightness in Brightness.values) {
      final signals = {
        for (final accent in AppAccent.values)
          () {
            final palette =
                SureTheme.fromAccent(accent.color, brightness).extension<SureColors>()!.palette;
            return (palette.success, palette.warning, palette.destructive);
          }(),
      };
      expect(signals, hasLength(1));
    }
  });
}
