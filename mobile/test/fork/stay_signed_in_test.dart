import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/background_access_token.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/user.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/screens/dashboard_screen.dart';
import 'package:sure_mobile/services/auth_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/fake_sqflite.dart';
import '../support/transaction_edit_fixtures.dart';
import 'support/transfer_fixtures.dart' show FakeAccountsProvider, FakeAuthProvider;

Map<String, Object> _tokens(String name, {Duration age = Duration.zero}) => {
      'access_token': 'access-$name',
      'refresh_token': 'refresh-$name',
      'token_type': 'Bearer',
      'expires_in': 3600,
      'created_at': DateTime.now().subtract(age).millisecondsSinceEpoch ~/ 1000,
    };

http.Response _refusal() => jsonResponse({'error': 'Invalid refresh token'}, 401);
http.Response _html(int status) => http.Response('<html>Please sign in</html>', status);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FutureOr<http.Response> Function(http.Request request) answer;
  late List<String> requests;

  final client = MockClient((request) async {
    requests.add('${request.method} ${request.url.path.split('/').last}');
    return answer(request);
  });

  void storeSession({Duration age = const Duration(hours: 2)}) =>
      FlutterSecureStorage.setMockInitialValues({
        'auth_tokens': jsonEncode(_tokens('old', age: age)),
        'user_data': jsonEncode({'id': 'anna', 'email': 'anna@example.com'}),
      });

  setUp(() {
    requests = [];
    storeSession();
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Sure',
      packageName: 'am.sure.mobile',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
    FakeSqflite.install();
    FakeSqflite.instance.transactions = [
      cachedTransaction().toDatabaseMap(),
      {
        ...cachedTransaction().toDatabaseMap(),
        'local_id': 'unsent',
        'server_id': null,
        'sync_status': 'pending',
      },
    ];
    Session.reset();
  });

  List<Object?> cachedRows() =>
      [for (final row in FakeSqflite.instance.transactions) row['local_id']];

  Future<void> whileSignedIn(Future<void> Function(AuthProvider auth) body) =>
      http.runWithClient(() async {
        final auth = AuthProvider();
        while (auth.isInitializing || !Session.current.isReady) {
          await Future<void>.delayed(Duration.zero);
        }
        await body(auth);
      }, () => client);

  test('the app starts with an expired token without asking the server', () async {
    answer = (_) => throw http.ClientException('refused');
    await whileSignedIn((auth) async {
      expect(auth.isAuthenticated, isTrue);
      expect(auth.user?.id, 'anna');
      expect(requests, isEmpty);
      expect(cachedRows(), ['local', 'unsent']);
    });
  });

  for (final (description, reply) in <(String, http.Response Function())>[
    ('no connection', () => throw http.ClientException('refused')),
    ('a timeout', () => throw TimeoutException('too long')),
    ('status 408', () => jsonResponse({'error': 'timeout'}, 408)),
    ('status 429', () => http.Response('Retry later', 429)),
    ('status 500', () => jsonResponse({'error': 'internal_server_error'}, 500)),
    ('a proxy without its server', () => _html(502)),
    ('a captive portal', () => _html(200)),
    ('a redirect to a login page', () => _html(302)),
    ('the 401 page of a gateway', () => _html(401)),
    ('the 401 JSON of a gateway', () => jsonResponse({'error': 'unauthorized'}, 401)),
  ]) {
    test('$description keeps the session and its data', () async {
      answer = (_) => reply();
      await whileSignedIn((auth) async {
        expect(await auth.getValidAccessToken(), 'access-old');
        expect(await backgroundAccessToken(), isNull);
        await auth.signOutIfRefused();
        expect(auth.isAuthenticated, isTrue);
        expect(auth.errorMessage, isNull);
        expect((await AuthService().getStoredTokens())?.refreshToken, 'refresh-old');
        expect(cachedRows(), ['local', 'unsent']);

        answer = (_) => jsonResponse(_tokens('new'));
        expect(await auth.getValidAccessToken(), 'access-new');
      });
    });
  }

  test('a refusal signs out, says why and keeps what was not sent', () async {
    answer = (_) => _refusal();
    await whileSignedIn((auth) async {
      expect(await auth.getValidAccessToken(), isNull);
      expect(auth.isAuthenticated, isFalse);
      expect(auth.errorMessage, 'Session expired. Please login again.');
      expect(await AuthService().getStoredTokens(), isNull);
      expect(cachedRows(), ['unsent']);
    });

    // The same person signs in again
    storeSession(age: Duration.zero);
    await whileSignedIn((_) async => expect(cachedRows(), ['unsent']));
  });

  testWidgets('a server that does not answer holds up nobody for long', (tester) async {
    final late = Completer<http.Response>();
    answer = (_) => late.future;
    await http.runWithClient(() async {
      final auth = AuthProvider();
      await tester.pump();
      String? token;
      unawaited(auth.getValidAccessToken().then((received) => token = received));
      await tester.pump(const Duration(seconds: 4));
      expect(token, isNull);
      await tester.pump(const Duration(seconds: 1));
      expect(token, 'access-old');

      late.complete(jsonResponse(_tokens('new')));
      await tester.pump();
      expect(auth.tokens?.accessToken, 'access-new');
    }, () => client);
  });

  test('what the user changed about themselves survives a restart', () async {
    User named(String id) =>
        User(id: id, email: 'new@example.com', uiLayout: 'dashboard', aiEnabled: true);

    await whileSignedIn((auth) async {
      await auth.showChangedUser(named('someone else'));
      expect(auth.user?.email, 'anna@example.com');

      await auth.showChangedUser(named('anna'));
      expect(auth.user?.email, 'new@example.com');
    });
    await whileSignedIn((auth) async => expect(auth.user?.email, 'new@example.com'));
  });

  group('after a 401', () {
    test('a token the server can renew stays', () async {
      storeSession(age: Duration.zero);
      answer = (_) => jsonResponse(_tokens('new'));
      await whileSignedIn((auth) async {
        await auth.signOutIfRefused();
        expect(auth.tokens?.accessToken, 'access-new');
      });
    });

    test('a token the server refuses to renew ends the session', () async {
      storeSession(age: Duration.zero);
      answer = (_) => _refusal();
      await whileSignedIn((auth) async {
        await auth.signOutIfRefused();
        expect(auth.isAuthenticated, isFalse);
      });
    });

    for (final (description, reply, staysSignedIn) in <(String, http.Response, bool)>[
      ('Sure refuses', jsonResponse({'error': 'unauthorized', 'message': 'invalid'}, 401), false),
      ('a gateway refuses', _html(401), true),
      ('nobody can check', _html(502), true),
      ('works', jsonResponse({'accounts': <Object>[]}), true),
    ]) {
      test('an API key that $description', () async {
        FlutterSecureStorage.setMockInitialValues({'auth_mode': 'api_key', 'api_key': 'key'});
        answer = (_) => reply;
        await whileSignedIn((auth) async {
          await auth.signOutIfRefused();
          expect(auth.isAuthenticated, staysSignedIn);
          expect(cachedRows(), contains('unsent'));
        });
      });
    }
  });

  test('only a 401 from Sure itself counts as an ended session', () {
    ForkApiException failure(http.Response response) => ForkApiException.fromResponse(response);

    expect(failure(jsonResponse({'error': 'unauthorized'}, 401)).isUnauthorized, isTrue);
    expect(failure(_html(401)).isUnauthorized, isFalse);
    expect(failure(_html(401)).isNetworkError, isTrue);
    expect(failure(_html(500)).statusCode, 500);
  });

  Future<void> pumpApp(WidgetTester tester, Widget home, {AuthProvider? auth}) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth ?? FakeAuthProvider()),
          ChangeNotifierProvider<AccountsProvider>.value(value: _RefusedAccounts()),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the dashboard has a 401 checked and does not call the accounts empty',
      (tester) async {
    final auth = _CheckingAuth();
    await pumpApp(tester, const DashboardScreen(), auth: auth);

    expect(auth.checks, 1);
    expect(find.textContaining('Sure ist gerade nicht erreichbar'), findsOneWidget);
    expect(find.text('Erneut versuchen'), findsOneWidget);
  });
}

class _RefusedAccounts extends FakeAccountsProvider {
  _RefusedAccounts() : super([]);

  @override
  bool get isLoading => false;
  @override
  bool get isInitializing => false;
  @override
  String? get errorMessage => 'unauthorized';

  @override
  Future<bool> fetchAccounts({required String accessToken, bool forceSync = false}) async => false;
}

class _CheckingAuth extends FakeAuthProvider {
  int checks = 0;

  @override
  Future<void> signOutIfRefused() async => checks++;
}
