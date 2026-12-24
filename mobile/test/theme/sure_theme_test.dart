import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/app_look.dart';
import 'package:sure_mobile/theme/sure_colors.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/theme/sure_tokens.dart';

void main() {
  for (final (brightness, theme) in [
    (Brightness.light, SureTheme.light),
    (Brightness.dark, SureTheme.dark),
  ]) {
    test('the ${brightness.name} theme takes its colors from the scheme', () {
      final scheme = theme.colorScheme;
      final palette = theme.extension<SureColors>()!.palette;
      final surfaces = AppSurfaces.of(scheme);

      expect(theme.brightness, brightness);
      expect(theme.textTheme.bodyMedium?.fontFamily, SureTokens.fontSans);
      expect(theme.scaffoldBackgroundColor, scheme.surface);
      expect(palette.surface, scheme.surface);
      expect(palette.link, scheme.primary);
      expect(palette.destructive, scheme.error);
      expect(theme.cardTheme.color, surfaces.card);
      expect(theme.bottomSheetTheme.backgroundColor, surfaces.sheet);
      expect(theme.floatingActionButtonTheme.backgroundColor, scheme.primary);
      expect(theme.floatingActionButtonTheme.foregroundColor, scheme.onPrimary);
    });

    test('the ${brightness.name} theme keeps full width form buttons of 48 px', () {
      expect(
        theme.elevatedButtonTheme.style?.minimumSize?.resolve({}),
        const Size(double.infinity, 48),
      );
      expect(theme.filledButtonTheme.style?.minimumSize?.resolve({}), const Size(64, 48));
    });
  }
}
