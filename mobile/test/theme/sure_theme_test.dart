import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/app_accent.dart';
import 'package:sure_mobile/fork/app_look.dart';
import 'package:sure_mobile/main.dart';
import 'package:sure_mobile/providers/theme_provider.dart';
import 'package:sure_mobile/services/preferences_service.dart';
import 'package:sure_mobile/theme/sure_colors.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/theme/sure_tokens.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PreferencesService.resetForTest();
  });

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

  testWidgets('a new accent recolors the running app and is kept', (tester) async {
    await tester.pumpWidget(const SureApp());
    MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));
    Color expected(AppAccent accent, Brightness brightness) =>
        SureTheme.fromAccent(accent.color, brightness).colorScheme.primary;

    expect(app().theme?.colorScheme.primary, expected(AppAccent.standard, Brightness.light));
    expect(app().darkTheme?.colorScheme.primary, expected(AppAccent.standard, Brightness.dark));
    expect(app().themeMode, ThemeMode.system);

    final context = tester.element(find.byType(AppWrapper));
    await context.read<ThemeProvider>().setAccent(AppAccent.red);
    await tester.pump();

    expect(app().theme?.colorScheme.primary, expected(AppAccent.red, Brightness.light));
    expect(app().darkTheme?.colorScheme.primary, expected(AppAccent.red, Brightness.dark));
    expect(await PreferencesService.instance.getAccent(), 'red');
  });
}
