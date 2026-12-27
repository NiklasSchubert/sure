import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/background_access_token.dart';
import 'package:sure_mobile/fork/budget_widget_background.dart';
import 'package:sure_mobile/fork/budget_widget_refresh.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/models/auth_tokens.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/services/auth_service.dart';
import 'package:sure_mobile/services/budgets_service.dart';

import '../support/budget_fixtures.dart';
import '../support/fake_sqflite.dart';

Map<String, Object> _tokensJson(String name, {required Duration age}) => {
      'access_token': 'access-$name',
      'refresh_token': 'refresh-$name',
      'token_type': 'Bearer',
      'expires_in': 3600,
      'created_at': DateTime.now().subtract(age).millisecondsSinceEpoch ~/ 1000,
    };

/// Takes each refresh token once, like the real one.
class _Server {
  final spent = <String>[];
  Future<void> Function() beforeAnswer = () async {};

  late final client = MockClient((request) async {
    final token = (jsonDecode(request.body) as Map)['refresh_token'] as String;
    final isKnown = !spent.contains(token);
    spent.add(token);
    await beforeAnswer();
    if (!isKnown) return http.Response('{"error":"Invalid refresh token"}', 401);
    return http.Response(jsonEncode(_tokensJson('new', age: Duration.zero)), 200);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Server server;
  late Completer<void> release;

  setUp(() {
    server = _Server();
    release = Completer();
    server.beforeAnswer = () => release.future;
    FlutterSecureStorage.setMockInitialValues({
      'auth_tokens': jsonEncode(_tokensJson('old', age: const Duration(hours: 2))),
      'user_data': jsonEncode({'id': 'anna', 'email': 'anna@example.com'}),
    });
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Sure',
      packageName: 'am.sure.mobile',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
    FakeSqflite.install();
    Session.reset();
  });

  Future<void> until(bool Function() condition) async {
    while (!condition()) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  }

  Future<AuthProvider> startApp() async {
    final auth = AuthProvider();
    await until(() => !auth.isInitializing);
    return auth;
  }

  Future<void> withServer(Future<void> Function() body) =>
      http.runWithClient(body, () => server.client);

  test('requests with an expired token share one refresh', () async {
    await withServer(() async {
      final auth = await startApp();
      final tokens = [auth.getValidAccessToken(), auth.getValidAccessToken()];
      release.complete();

      expect(await Future.wait(tokens), ['access-new', 'access-new']);
      expect(server.spent, ['refresh-old']);
      expect(auth.isAuthenticated, isTrue);
    });
  });

  test('the app waits for a refresh in the background and takes its tokens', () async {
    await withServer(() async {
      final background = backgroundAccessToken();
      await until(() => server.spent.isNotEmpty);
      final auth = await startApp();
      final token = auth.getValidAccessToken();
      release.complete();

      expect(await background, 'access-new');
      expect(await token, 'access-new');
      expect(auth.tokens?.accessToken, 'access-new');
      expect(server.spent, ['refresh-old']);
    });
  });

  test('the background waits for the app the same way', () async {
    await withServer(() async {
      final auth = await startApp();
      final token = auth.getValidAccessToken();
      await until(() => server.spent.isNotEmpty);
      final background = backgroundAccessToken();
      await pumpEventQueue();
      release.complete();

      expect(await background, 'access-new');
      expect(await token, 'access-new');
      expect(server.spent, ['refresh-old']);
    });
  });

  test('a refresh killed halfway does not hold up later ones for long', () async {
    final longAgo = DateTime.now().subtract(const Duration(minutes: 1));
    SharedPreferences.setMockInitialValues({tokenRefreshSinceKey: longAgo.millisecondsSinceEpoch});
    release.complete();

    await withServer(() async => expect(await backgroundAccessToken(), 'access-new'));
    expect((await SharedPreferences.getInstance()).containsKey(tokenRefreshSinceKey), isFalse);
  });

  test('a refresh that ends after the sign-out does not sign in again', () async {
    await withServer(() async {
      final auth = await startApp();
      final token = auth.getValidAccessToken();
      await until(() => server.spent.isNotEmpty);
      await auth.logout();
      release.complete();

      expect(await token, isNull);
      expect(auth.tokens, isNull);
      expect(await AuthService().getStoredTokens(), isNull);
    });
  });

  test('a refresh that ends after someone else signed in leaves their session alone', () async {
    final storage = AuthService();
    await withServer(() async {
      final auth = await startApp();
      final token = auth.getValidAccessToken();
      await until(() => server.spent.isNotEmpty);
      await auth.logout();
      const secureStorage = FlutterSecureStorage();
      await secureStorage.write(
        key: 'auth_tokens',
        value: jsonEncode(_tokensJson('ben', age: Duration.zero)),
      );
      await secureStorage.write(
        key: 'user_data',
        value: jsonEncode({'id': 'ben', 'email': 'ben@example.com'}),
      );
      release.complete();
      expect(await token, isNull);
      await pumpEventQueue();

      expect((await storage.getStoredTokens())?.refreshToken, 'refresh-ben');
      expect((await storage.getStoredUser())?.id, 'ben');
    });
  });

  group('replacing the tokens', () {
    AuthTokens tokens(String name) => AuthTokens.fromJson(_tokensJson(name, age: Duration.zero));

    setUp(() => FlutterSecureStorage.setMockInitialValues({
          'auth_tokens': jsonEncode(_tokensJson('old', age: Duration.zero)),
          'user_data': jsonEncode({'id': 'anna', 'email': 'anna@example.com'}),
        }));

    test('has whoever is refused meanwhile wait, instead of signing out', () async {
      await withServer(() async {
        final auth = await startApp();
        final asked = <String>[];
        final answer = Completer<AuthTokens>();
        final replacing = auth.replaceTokens((accessToken) {
          asked.add(accessToken);
          return answer.future;
        });
        await until(() => asked.isNotEmpty);
        final refused = auth.signOutIfRefused();
        await pumpEventQueue();
        answer.complete(tokens('replaced'));
        await Future.wait([replacing, refused]);

        expect(asked, ['access-old']);
        expect(server.spent, isEmpty);
        expect(await auth.getValidAccessToken(), 'access-replaced');
        expect((await AuthService().getStoredTokens())?.refreshToken, 'refresh-replaced');
      });
    });

    test('keeps the tokens when the server refuses, and can refresh later', () async {
      release.complete();
      await withServer(() async {
        final auth = await startApp();
        await expectLater(
          auth.replaceTokens((_) async => throw const ForkApiException(422)),
          throwsA(isA<ForkApiException>()),
        );
        expect(await auth.getValidAccessToken(), 'access-old');
        expect((await AuthService().getStoredTokens())?.accessToken, 'access-old');

        await auth.signOutIfRefused();
        expect(await auth.getValidAccessToken(), 'access-new');
      });
    });

    test('sends nothing for someone who signed in while it waited', () async {
      await withServer(() async {
        final auth = await startApp();
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(tokenRefreshSinceKey, DateTime.now().millisecondsSinceEpoch);
        final asked = <String>[];
        final replacing = expectLater(
          auth.replaceTokens((accessToken) async {
            asked.add(accessToken);
            return tokens('replaced');
          }),
          throwsA(isA<ForkApiException>()),
        );
        await pumpEventQueue();
        await auth.logout();
        await const FlutterSecureStorage().write(
          key: 'auth_tokens',
          value: jsonEncode(_tokensJson('ben', age: Duration.zero)),
        );
        await prefs.remove(tokenRefreshSinceKey);
        await replacing;

        expect(asked, isEmpty);
        expect((await AuthService().getStoredTokens())?.accessToken, 'access-ben');
      });
    });

    test('stores nothing after a sign-out', () async {
      await withServer(() async {
        final auth = await startApp();
        final answer = Completer<AuthTokens>();
        var hasAsked = false;
        final replacing = auth.replaceTokens((_) {
          hasAsked = true;
          return answer.future;
        });
        await until(() => hasAsked);
        await auth.logout();
        answer.complete(tokens('replaced'));
        await replacing;

        expect(auth.tokens, isNull);
        expect(await AuthService().getStoredTokens(), isNull);
      });
    });
  });

  group('the background job', () {
    Future<void> signOut() => AuthService().logout();

    test('stores no tokens after a sign-out', () async {
      await withServer(() async {
        final background = backgroundAccessToken();
        await until(() => server.spent.isNotEmpty);
        await signOut();
        release.complete();

        expect(await background, isNull);
        expect(await AuthService().getStoredTokens(), isNull);
      });
    });

    test('hands no budget to the widgets after a sign-out', () async {
      const homeWidget = MethodChannel('home_widget');
      final saved = <String, Object?>{};
      messenger.setMockMethodCallHandler(homeWidget, (call) async {
        if (call.method == 'saveWidgetData') {
          final arguments = call.arguments as Map;
          saved[arguments['id'] as String] = arguments['data'];
        }
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(homeWidget, null));
      release.complete();
      Future<void> refresh({required Future<void> Function() during}) => withServer(
            () => refreshStoredSessionsWidgets(
              service: BudgetsService(
                client: MockClient((request) async {
                  await during();
                  return budgetsMockHandler()(request);
                }),
              ),
            ),
          );

      await refresh(during: () async {});
      expect(saved[budgetWidgetSnapshotKey], isNotNull);
      expect(saved['budget_widget_logged_out'], isNull);

      await refresh(during: signOut);
      expect(saved[budgetWidgetSnapshotKey], isNull);
      expect(saved['budget_widget_logged_out'], isTrue);
    });
  });
}
