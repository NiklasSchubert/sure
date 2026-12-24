import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/app_accent.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/theme_provider.dart';
import 'package:sure_mobile/screens/settings_screen.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/contrast.dart';
import '../support/fake_sqflite.dart';
import '../support/feedback.dart';
import '../support/signed_in_auth.dart';

void main() {
  late PendingAuthProvider auth;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    FakeSqflite.install();
    PackageInfo.setMockInitialValues(
      appName: 'Sure',
      packageName: 'sure',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
    auth = PendingAuthProvider();
  });

  Future<void> pump(WidgetTester tester, {ThemeData? theme}) async {
    tester.view.physicalSize = const Size(1000, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
        ],
        child: MaterialApp(
          theme: theme,
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SettingsScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester, String action) async {
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, action));
    await pumpAnimations(tester);
  }

  testWidgets('signing out shows that it runs, and that it failed', (tester) async {
    await pump(tester);
    await confirm(tester, 'Abmelden');
    expect(find.byType(BusySpinner), findsOneWidget);
    await tester.tap(find.text('Abmelden'));
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(auth.calls, ['sign out']);

    auth.signOut.completeError(StateError('keystore'));
    await tester.pumpAndSettle();
    expect(find.byType(BusySpinner), findsNothing);
    expect(find.text('Das Abmelden hat nicht geklappt. Versuch es noch einmal.'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('takes its colors from the theme (${brightness.name})', (tester) async {
      final theme = SureTheme.fromAccent(AppAccent.pink.color, brightness);
      final scheme = theme.colorScheme;
      await pump(tester, theme: theme);

      Color? colorOf(String text) => tester.widget<Text>(find.text(text)).style?.color;
      for (final heading in ['Darstellung', 'Verbindung', 'Datenverwaltung', 'Sicherheit']) {
        expect(colorOf(heading), scheme.onSurfaceVariant, reason: heading);
      }
      expect(colorOf('Gefahrenbereich'), scheme.error);
      for (final icon in [Icons.restart_alt, Icons.delete_forever]) {
        expect(tester.widget<Icon>(find.byIcon(icon)).color, scheme.error);
      }

      await confirm(tester, 'Abmelden');
      auth.signOut.completeError(StateError('keystore'));
      await tester.pumpAndSettle();
      expect(tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor, scheme.error);
      expect(contrast(scheme.error, scheme.onInverseSurface), greaterThanOrEqualTo(4.5));
    });
  }

  for (final (action, path) in [
    ('Benutzerkonto zurücksetzen', '/api/v1/users/reset'),
    ('Benutzerkonto löschen', '/api/v1/users/me'),
  ]) {
    testWidgets('"$action" shows progress and a failure without the exception', (tester) async {
      final answer = Completer<http.Response>();
      final paths = <String>[];
      await http.runWithClient(() async {
        await pump(tester);
        await confirm(tester, action);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(paths, [path]);

        answer.completeError(http.ClientException('Connection reset by peer'));
        await tester.pumpAndSettle();
        expect(
          find.text('Netzwerkfehler. Prüf deine Internetverbindung und versuch es noch einmal.'),
          findsOneWidget,
        );
        expect(find.byType(CircularProgressIndicator), findsNothing);
      }, () => MockClient((request) {
            paths.add(request.url.path);
            return answer.future;
          }));
    });
  }
}
