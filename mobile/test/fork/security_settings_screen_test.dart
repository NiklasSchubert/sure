import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/security_settings_screen.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/strings/security_strings.dart';
import 'package:sure_mobile/services/api_config.dart';
import 'package:sure_mobile/services/log_service.dart';

import '../support/messages.dart';
import 'support/account_settings_server.dart';

const _secret = 'JBSWY3DPEHPK3PXP';
const _backupCodes = ['1111aaaa', '2222bbbb'];
const _otpauthUrl = 'otpauth://totp/Sure:ada?secret=$_secret';
const _wrongPassword = 'Wrong password';

void main() {
  const strings = SecurityStrings(Locale('en'));
  late AccountSettingsServer server;
  late Map<String, dynamic> security;
  late List<Uri> opened;
  late bool canOpenLinks;
  late List<String> copied;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
    LogService.instance.clear();
    opened = [];
    canOpenLinks = true;
    copied = [];
    security = {
      'has_password': true,
      'password_changeable': true,
      'two_factor_enabled': false,
      'two_factor_available': true,
      'sso_identities': [
        {'id': 'google', 'name': 'Google', 'email': 'ada@gmail.com', 'last_used_at': null},
      ],
      'sso_disconnectable': true,
    };
    server = AccountSettingsServer();
    server.intercept = (request) => switch (request.url.path.replaceFirst('/api/v1/users/me/', '')) {
          'security' => jsonResponse(security),
          'password' => jsonResponse({
              'access_token': 'new-access',
              'refresh_token': 'new-refresh',
              'token_type': 'Bearer',
              'expires_in': 3600,
              'created_at': 1,
            }),
          'two_factor/setup' => jsonResponse({'secret': _secret, 'otpauth_url': _otpauthUrl}),
          'two_factor/confirm' => jsonResponse({'backup_codes': _backupCodes}),
          'two_factor/disable' || 'sso_identities/google' => http.Response('', 204),
          _ => null,
        };
  });

  Future<void> pump(WidgetTester tester, {Locale locale = const Locale('en')}) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    return server.pump(
      tester,
      SecuritySettingsScreen(
        client: server.client,
        openLink: (uri) async {
          opened.add(uri);
          return canOpenLinks;
        },
      ),
      locale: locale,
    );
  }

  /// Fails every request to [path] the way the server would.
  void answer(String path, int status, [Object? body]) {
    final usual = server.intercept;
    server.intercept = (request) =>
        request.url.path.endsWith(path) ? jsonResponse(body, status) : usual(request);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  VoidCallback? onTapOf(WidgetTester tester, String title) =>
      tester.widget<ListTile>(find.widgetWithText(ListTile, title)).onTap;

  group('the password', () {
    Future<void> enter(WidgetTester tester, {String repeated = 'new secret'}) async {
      await tap(tester, strings.changePassword);
      await tester.enterText(field(strings.currentPassword), 'old secret');
      await tester.enterText(field(strings.newPassword), 'new secret');
      await tester.enterText(field(strings.repeatPassword), repeated);
      await tap(tester, 'Save');
    }

    testWidgets('changes, and the app goes on with the new sign-in', (tester) async {
      await pump(tester);
      await enter(tester);

      expect(server.writes, [
        [
          'PATCH',
          'users/me/password',
          {
            'current_password': 'old secret',
            'password': 'new secret',
            'password_confirmation': 'new secret',
          },
        ],
      ]);
      expect(server.auth.tokens?.accessToken, 'new-access');
      expect(server.auth.tokens?.refreshToken, 'new-refresh');
      expectPlainMessage(tester, strings.passwordChanged);
      expect(find.text(strings.newPassword), findsNothing);
    });

    testWidgets('is hidden until asked to show', (tester) async {
      await pump(tester);
      await tap(tester, strings.changePassword);

      EditableText entry() => tester.widget(find.byType(EditableText).first);
      expect(entry().obscureText, isTrue);
      await tester.tap(find.byTooltip(strings.showPassword).first);
      await tester.pump();
      expect(entry().obscureText, isFalse);
    });

    testWidgets('is checked before it is sent', (tester) async {
      await pump(tester);
      await enter(tester, repeated: 'other');
      expect(find.text(strings.passwordsDiffer), findsOneWidget);

      await tester.enterText(field(strings.newPassword), 'short');
      await tap(tester, 'Save');
      expect(find.text(strings.passwordTooShort), findsOneWidget);
      expect(server.writes, isEmpty);
    });

    testWidgets('stays in the form with the reason when refused', (tester) async {
      answer('/password', 422, {'error': 'validation_failed', 'message': _wrongPassword});
      await pump(tester);
      await enter(tester);

      expectErrorInSaveBar(tester, _wrongPassword);
      expect(server.auth.tokens, isNull);
    });

    testWidgets('may have changed when the answer is missing', (tester) async {
      answer('/password', 502);
      await pump(tester);
      await enter(tester);

      expectErrorInSaveBar(tester, strings.passwordUnanswered);
    });

    testWidgets('says to wait after too many tries', (tester) async {
      answer('/password', 429, {'error': 'Rate limit exceeded. Try again later.'});
      await pump(tester);
      await enter(tester);

      expectErrorInSaveBar(tester, 'Too many tries. Wait a minute, then try again.');
    });

    for (final (reason, changes) in [
      ('only SSO signs in', {'password_changeable': false}),
      ('there is none', {'has_password': false}),
    ]) {
      testWidgets('cannot be changed where $reason', (tester) async {
        security = {...security, ...changes};
        await pump(tester);

        expect(onTapOf(tester, strings.changePassword), isNull);
        expect(find.text(strings.managedElsewhere), findsWidgets);
      });
    }
  });

  group('two-factor sign-in', () {
    Future<void> openSetup(WidgetTester tester) async {
      await pump(tester);
      await tap(tester, strings.twoFactor);
    }

    Future<void> confirm(WidgetTester tester, {String code = '123 456'}) async {
      await tester.enterText(field(strings.code), code);
      await tester.enterText(field(strings.password), 'my secret');
      await tap(tester, strings.turnOn);
    }

    testWidgets('turns on with a code, and shows the backup codes once', (tester) async {
      await openSetup(tester);
      expect(find.text(_secret), findsOneWidget);
      await tap(tester, strings.openAuthenticator);
      expect(opened, [Uri.parse(_otpauthUrl)]);
      await tester.tap(find.byTooltip(strings.copyKey));
      await tester.pumpAndSettle();
      expect(copied, [_secret]);
      expect(find.byTooltip(strings.keyCopied), findsOneWidget);

      security = {...security, 'two_factor_enabled': true};
      await confirm(tester);
      expect(server.writes, [
        ['POST', 'users/me/two_factor/setup', null],
        ['POST', 'users/me/two_factor/confirm', {'password': 'my secret', 'code': '123456'}],
      ]);
      expect(find.text(_backupCodes.join('\n')), findsOneWidget);
      expect(find.text(_secret), findsNothing);
      await tap(tester, strings.copyCodes);
      expect(copied.last, _backupCodes.join('\n'));
      expect(find.text(strings.codesCopied), findsOneWidget);

      await tap(tester, strings.codesSaved);
      expect(find.text(strings.twoFactorOn), findsOneWidget);
      expect(find.text(_backupCodes.join('\n')), findsNothing);
    });

    testWidgets('leaves no secret in the log or on the phone', (tester) async {
      await openSetup(tester);
      await confirm(tester);
      expect(find.text(_backupCodes.join('\n')), findsOneWidget);

      final prefs = await SharedPreferences.getInstance();
      final kept = [
        for (final entry in LogService.instance.logs) entry.message,
        for (final key in prefs.getKeys()) '${prefs.get(key)}',
      ].join('\n');
      for (final secret in [_secret, 'my secret', ..._backupCodes]) {
        expect(kept, isNot(contains(secret)));
      }
    });

    testWidgets('asks before the backup codes are gone', (tester) async {
      await openSetup(tester);
      await confirm(tester);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text(strings.leaveCodesQuestion), findsOneWidget);
      await tap(tester, 'Cancel');
      expect(find.text(_backupCodes.join('\n')), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tap(tester, strings.codesSaved);
      expect(find.text(strings.linkedAccounts), findsOneWidget);
    });

    testWidgets('keeps the key when the server refuses the code', (tester) async {
      answer('/confirm', 422, {'error': 'invalid_code', 'message': 'Invalid code'});
      await openSetup(tester);
      await confirm(tester);

      expectErrorInSaveBar(tester, 'Invalid code');
      expect(find.text(_secret), findsOneWidget);
    });

    testWidgets('needs six digits', (tester) async {
      await openSetup(tester);
      await confirm(tester, code: '12345');

      expect(find.text(strings.codeMissing), findsOneWidget);
      expect(server.writes, hasLength(1));
    });

    testWidgets('may be on when the answer is missing', (tester) async {
      answer('/confirm', 504);
      await openSetup(tester);
      await confirm(tester);

      expectErrorInSaveBar(tester, strings.twoFactorUnanswered);
    });

    testWidgets('says when no authenticator app opens', (tester) async {
      canOpenLinks = false;
      await openSetup(tester);
      await tap(tester, strings.openAuthenticator);

      expectErrorInSaveBar(tester, strings.noAuthenticator);
    });

    testWidgets('can be tried again when the key does not load', (tester) async {
      final usual = server.intercept;
      answer('/setup', 503);
      await openSetup(tester);
      expect(find.text(_secret), findsNothing);

      server.intercept = usual;
      await tap(tester, 'Try Again');
      expect(find.text(_secret), findsOneWidget);
    });

    testWidgets('turns off with the password', (tester) async {
      security = {...security, 'two_factor_enabled': true};
      await pump(tester);
      final usual = server.intercept;
      answer('/disable', 422, {'error': 'invalid_password', 'message': _wrongPassword});
      await tap(tester, strings.twoFactor);
      await tap(tester, strings.turnOff);
      expect(find.text(strings.passwordMissing), findsOneWidget);
      expect(server.writes, isEmpty);

      await tester.enterText(field(strings.password), 'my secret');
      await tap(tester, strings.turnOff);
      expect(find.text(_wrongPassword), findsOneWidget);

      server.intercept = usual;
      security = {...security, 'two_factor_enabled': false};
      await tap(tester, strings.turnOff);
      expect(server.writes.last, [
        'POST', 'users/me/two_factor/disable', {'password': 'my secret'}, //
      ]);
      expectPlainMessage(tester, strings.twoFactorTurnedOff);
      expect(find.text(strings.twoFactorOff), findsOneWidget);
    });

    for (final (reason, changes, hint) in [
      ('without a password', {'has_password': false}, strings.managedElsewhere),
      ('in the demo household', {'two_factor_available': false}, strings.twoFactorUnavailable),
    ]) {
      testWidgets('is closed $reason', (tester) async {
        security = {...security, ...changes};
        await pump(tester);

        expect(onTapOf(tester, strings.twoFactor), isNull);
        expect(find.text(hint), findsWidgets);
      });
    }
  });

  group('linked accounts', () {
    testWidgets('disconnect after a question', (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip(strings.disconnect));
      await tester.pumpAndSettle();
      await tap(tester, 'Cancel');
      expect(server.writes, isEmpty);

      await tester.tap(find.byTooltip(strings.disconnect));
      await tester.pumpAndSettle();
      security = {...security, 'sso_identities': <Object>[]};
      await tap(tester, strings.disconnect);
      expect(server.writes, [['DELETE', 'users/me/sso_identities/google', null]]);
      expectPlainMessage(tester, strings.disconnected('Google'));
      expect(find.text(strings.linkedAccounts), findsNothing);
    });

    testWidgets('keep the only way to sign in', (tester) async {
      security = {...security, 'has_password': false, 'sso_disconnectable': false};
      await pump(tester);

      expect(find.byTooltip(strings.disconnect), findsNothing);
      expect(find.textContaining(strings.onlySignIn), findsOneWidget);
    });
  });

  testWidgets('passkeys open in the web app', (tester) async {
    await pump(tester);
    await tap(tester, strings.passkeys);

    expect(opened, [Uri.parse('${ApiConfig.baseUrl}/settings/security')]);
  });

  for (final (reason, status, body, message) in [
    ('an older server', 404, {'status': 404, 'error': 'Not Found'}, 'Your server cannot change'),
    ('an API key', 403, {'error': 'app_sign_in_required'}, 'You are signed in with an API key'),
  ]) {
    testWidgets('explains $reason', (tester) async {
      answer('/security', status, body);
      await pump(tester);

      expect(find.textContaining(message), findsOneWidget);
      expect(find.text(strings.changePassword), findsNothing);
    });
  }

  testWidgets('offline it can be tried again', (tester) async {
    final usual = server.intercept;
    server.intercept = (_) => throw http.ClientException('offline');
    await pump(tester);
    expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);

    server.intercept = usual;
    await tap(tester, 'Try Again');
    expect(find.text(strings.changePassword), findsOneWidget);
  });

  testWidgets('fits a small phone with large German text', (tester) async {
    await server.pump(
      tester,
      SecuritySettingsScreen(client: server.client),
      locale: const Locale('de'),
      size: const Size(320, 640),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text(const SecurityStrings(Locale('de')).changePassword));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
