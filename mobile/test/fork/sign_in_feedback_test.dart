import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/enable_ai_dialog.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/screens/backend_config_screen.dart';
import 'package:sure_mobile/screens/biometric_lock_screen.dart';
import 'package:sure_mobile/screens/login_screen.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_button.dart';

import '../support/fake_sqflite.dart';
import '../support/feedback.dart';
import '../support/signed_in_auth.dart';
import '../support/taps.dart';

const _networkError = 'Netzwerkfehler. Prüf deine Internetverbindung und versuch es noch einmal.';

void main() {
  late PendingAuthProvider auth;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    FakeSqflite.install();
    auth = PendingAuthProvider();
  });

  Future<void> pump(WidgetTester tester, Widget screen, {bool settles = true}) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp(
          theme: SureTheme.light,
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: screen,
        ),
      ),
    );
    settles ? await tester.pumpAndSettle() : await pumpAnimations(tester);
  }

  group('signing in', () {
    SureButton button(WidgetTester tester, String label) =>
        tester.widget<SureButton>(find.widgetWithText(SureButton, label));

    testWidgets('with SSO shows the progress on the button of the provider', (tester) async {
      await pump(tester, const LoginScreen());
      await tapControl(tester, find.text('Authentik'));
      await tester.pump();
      expect(button(tester, 'Authentik').loading, isTrue);
      expect(button(tester, 'Other').loading, isFalse);
      expect(button(tester, 'Other').onPressed, isNull);
      expect(button(tester, 'Anmelden').loading, isFalse);
      expect(button(tester, 'Anmelden').onPressed, isNull);

      auth.answer.complete('Unable to open browser for sign-in.');
      await tester.pumpAndSettle();
      expect(button(tester, 'Authentik').loading, isFalse);
      expect(
        find.text('Der Browser konnte für die Anmeldung nicht geöffnet werden.'),
        findsOneWidget,
      );
    });

    testWidgets('with a password is sent once', (tester) async {
      await pump(tester, const LoginScreen());
      await tapControl(tester, find.text('Anmelden'));
      await tester.pump();
      expect(button(tester, 'Anmelden').loading, isTrue);

      // The keyboard submits without the button
      await tester.showKeyboard(find.byType(TextFormField).last);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(auth.calls, ['password']);
      auth.answer.complete('Network error');
      await tester.pump();
      expect(find.text(_networkError), findsOneWidget);
    });

    testWidgets('with a refused API key keeps it for another try', (tester) async {
      await pump(tester, const LoginScreen());
      await tapControl(tester, find.text('Mit API-Schlüssel anmelden'));
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byType(ApiKeyLoginDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, 'secret');
      await tester.pump();
      final submit = find.descendant(
        of: find.byType(ApiKeyLoginDialog),
        matching: find.byType(FilledButton),
      );
      await tester.tap(submit);
      await tester.pump();
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      expect(
        find.descendant(of: submit, matching: find.byType(CircularProgressIndicator)),
        findsOneWidget,
      );

      auth.answer.complete('Invalid API key');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).decoration?.errorText, 'Ungültiger API-Schlüssel');
      expect(tester.widget<TextField>(field).controller?.text, 'secret');

      await tester.tap(submit);
      await tester.pump();
      auth.answer.complete(null);
      await tester.pumpAndSettle();
      expect(auth.calls, ['API key secret', 'API key secret']);
      expect(find.byType(ApiKeyLoginDialog), findsNothing);
    });
  });

  group('the connection test', () {
    Future<void> check(
      WidgetTester tester,
      Future<http.Response> Function() answer, {
      required String shows,
    }) {
      return http.runWithClient(() async {
        await pump(tester, const BackendConfigScreen());
        await tester.enterText(find.byType(TextFormField), 'https://sure.example.com');
        await tester.tap(find.text('Verbindung testen'));
        await tester.pump();
        expect(find.text('Wird getestet …'), findsOneWidget);
        await tester.pump(const Duration(seconds: 11));
        await tester.pumpAndSettle();
        expect(find.text(shows), findsOneWidget);
        expect(find.textContaining('Exception'), findsNothing);
      }, () => MockClient((_) => answer()));
    }

    testWidgets('names a wrong address without the exception', (tester) async {
      await check(
        tester,
        () => Future.delayed(
          const Duration(seconds: 1),
          () => throw http.ClientException('Failed host lookup'),
        ),
        shows: 'Unter dieser Adresse antwortet nichts. Prüf die URL und deine Internetverbindung.',
      );
    });

    testWidgets('names a server that does not answer', (tester) async {
      await check(
        tester,
        () => Completer<http.Response>().future,
        shows: 'Zeitüberschreitung bei der Verbindung. Prüf die URL und versuch es noch einmal.',
      );
    });
  });

  testWidgets('the lock screen shows that it signs out', (tester) async {
    await pump(
      tester,
      BiometricLockScreen(onUnlocked: () {}, onLogout: () => auth.logout()),
      // Nothing answers the prompt here, so its button spins on
      settles: false,
    );
    await tester.tap(find.text('Abmelden'));
    await tester.tap(find.text('Abmelden'));
    await tester.pump();
    expect(spinnerIn<TextButton>('Abmelden'), findsOneWidget);
    expect(auth.calls, ['sign out']);
  });

  group('turning on the assistant', () {
    late bool? isEnabled;

    Future<void> ask(WidgetTester tester) async {
      isEnabled = null;
      await pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => isEnabled = await askToEnableAi(context),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton));
      await tester.tap(find.byType(FilledButton), warnIfMissed: false);
      await tester.pump();
      expect(auth.calls, ['enable AI']);
    }

    testWidgets('keeps asking until the server has done it', (tester) async {
      await ask(tester);
      expect(
        find.descendant(
          of: find.byType(FilledButton),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );

      auth.answer.complete('Network error');
      await tester.pumpAndSettle();
      expect(find.text(_networkError), findsOneWidget);

      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      auth.answer.complete(null);
      await tester.pumpAndSettle();
      expect(isEnabled, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('still says that it failed once dismissed', (tester) async {
      await ask(tester);
      await tester.tapAt(const Offset(5, 5));
      await pumpAnimations(tester);
      expect(isEnabled, isFalse);

      auth.answer.complete('Network error');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(SnackBar, _networkError), findsOneWidget);
    });
  });
}
