import 'dart:typed_data';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/accent_settings.dart';
import 'package:sure_mobile/fork/app_accent.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/theme_provider.dart';
import 'package:sure_mobile/services/preferences_service.dart';

const _wallpaperAccent = Color(0xFF123456);
const _tonesPerPalette = 13;
const _palettes = 5;

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  void answerWith(Future<Object?> Function() answer) {
    messenger.setMockMethodCallHandler(DynamicColorPlugin.channel, (_) => answer());
    addTearDown(() => messenger.setMockMethodCallHandler(DynamicColorPlugin.channel, null));
  }

  void useWallpaper([Color accent = _wallpaperAccent]) => answerWith(
        () async => Int32List.fromList(
          List.filled(_tonesPerPalette * _palettes, accent.toARGB32()),
        ),
      );

  Future<void> returnToApp() async {
    WidgetsBinding.instance
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpEventQueue();
  }

  Future<ThemeProvider> restart() async {
    PreferencesService.resetForTest();
    final themeProvider = ThemeProvider();
    addTearDown(themeProvider.dispose);
    await themeProvider.ready;
    return themeProvider;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    answerWith(() async => null);
  });

  Future<void> pump(WidgetTester tester, ThemeProvider themeProvider) => tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: themeProvider,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: AccentSettings()),
          ),
        ),
      );

  test('the wallpaper sets the accent until the user turns it off', () async {
    useWallpaper();
    final themeProvider = await restart();
    expect(themeProvider.usesSystemColors, isTrue);
    expect(themeProvider.accentColor, _wallpaperAccent);

    await themeProvider.setUsesSystemColors(false);
    await themeProvider.setAccent(AppAccent.orange);
    expect(themeProvider.accentColor, AppAccent.orange.color);

    final restarted = await restart();
    expect(restarted.usesSystemColors, isFalse);
    expect(restarted.accentColor, AppAccent.orange.color);
  });

  test('a wallpaper changed in the background shows on return, once', () async {
    useWallpaper();
    final themeProvider = await restart();
    var changes = 0;
    themeProvider.addListener(() => changes++);

    await returnToApp();
    expect(changes, 0);

    const newAccent = Color(0xFF654321);
    useWallpaper(newAccent);
    await returnToApp();
    expect(themeProvider.accentColor, newAccent);
    expect(changes, 1);
  });

  test('a disposed provider no longer asks for the wallpaper', () async {
    var requests = 0;
    answerWith(() async {
      requests++;
      return null;
    });
    final themeProvider = ThemeProvider();
    await themeProvider.ready;
    expect(requests, 1);
    await returnToApp();
    expect(requests, 2);

    themeProvider.dispose();
    await returnToApp();
    expect(requests, 2);
  });

  test('without a wallpaper accent the chosen one counts', () async {
    final themeProvider = await restart();
    expect(themeProvider.supportsSystemColors, isFalse);
    expect(themeProvider.accentColor, AppAccent.standard.color);
  });

  test('a failure of the system does not lose the chosen accent', () async {
    SharedPreferences.setMockInitialValues({'accent': 'teal'});
    answerWith(() async => throw PlatformException(code: 'failed'));
    final themeProvider = await restart();
    expect(themeProvider.supportsSystemColors, isFalse);
    expect(themeProvider.accentColor, AppAccent.teal.color);
  });

  test('an unknown stored accent falls back to the standard one', () async {
    SharedPreferences.setMockInitialValues({'accent': 'mauve'});
    expect((await restart()).accent, AppAccent.standard);
  });

  testWidgets('the switch hides the accents while the system decides', (tester) async {
    useWallpaper();
    final themeProvider = await restart();
    await pump(tester, themeProvider);
    expect(find.text('Accent color'), findsNothing);

    await tester.tap(find.text('Use system colors'));
    await tester.pumpAndSettle();
    expect(themeProvider.usesSystemColors, isFalse);
    expect(find.text('Accent color'), findsOneWidget);
  });

  testWidgets('without system colors there is no switch, and a tap picks an accent', (tester) async {
    final semantics = tester.ensureSemantics();
    final themeProvider = await restart();
    await pump(tester, themeProvider);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.byType(IconButton), findsNWidgets(AppAccent.values.length));

    SemanticsNode green() => tester.getSemantics(find.byTooltip('Green'));
    expect(green(), containsSemantics(isSelected: false));
    await tester.tap(find.byTooltip('Green'));
    await tester.pumpAndSettle();
    expect(themeProvider.accent, AppAccent.green);
    expect(green(), containsSemantics(isSelected: true, isButton: true, tooltip: 'Green'));
    semantics.dispose();
  });
}
