import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_scope.dart';
import 'package:sure_mobile/fork/downloaded_accounts.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/sync_banner.dart';
import 'package:sure_mobile/fork/transactions_tab_screen.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/tag_fakes.dart';
import '../support/transaction_edit_fixtures.dart';
import 'support/transfer_fixtures.dart' show FakeAccountsProvider, FakeAuthProvider, FakeConnectivity;

class _Accounts extends FakeAccountsProvider {
  _Accounts() : super([]);

  @override
  Future<bool> fetchAccounts({required String accessToken, bool forceSync = false}) async => true;
}

class _Connection extends FakeConnectivity {
  _Connection({super.isOnline});

  void restore() {
    isOnline = true;
    notifyListeners();
  }
}

class _Auth extends FakeAuthProvider {
  int checks = 0;

  @override
  Future<void> signOutIfRefused() async => checks++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final today = DateTime.now().toIso8601String().substring(0, 10);

  late bool isReachable;
  late List<String> requests;
  late _Connection connection;
  late _Auth auth;
  http.Response? refusal;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    Session.reset();
    DownloadedAccounts.instance.add(null);
    isReachable = true;
    requests = [];
    connection = _Connection();
    auth = _Auth();
    refusal = null;
    FakeSqflite.instance.transactions = [
      {
        ...cachedTransaction().copyWith(date: today).toDatabaseMap(),
        'server_id': null,
        'sync_status': 'pending',
      },
    ];
  });

  final client = MockClient((request) async {
    final name = '${request.method} ${request.url.path.split('/').last}';
    if (!name.endsWith('merchants')) requests.add(name);
    if (!isReachable) throw http.ClientException('refused');
    if (refusal case final refusal?) return refusal;
    final uploaded = {...transactionJson(date: today), 'id': 'new'};
    return switch (name) {
      'POST transactions' when jsonDecode(request.body)['transaction']['external_id'] == 'local' =>
        jsonResponse(uploaded, 201),
      'GET transactions' => jsonResponse({
          'transactions': [uploaded],
          'pagination': {'page': 1, 'per_page': 100, 'total_count': 1, 'total_pages': 1},
        }),
      'GET accounts' => jsonResponse({'accounts': <Object>[]}),
      _ => http.Response('', 404),
    };
  });

  Future<void> onTab(WidgetTester tester, Future<void> Function() body) {
    return http.runWithClient(() async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<AccountsProvider>(create: (_) => _Accounts()),
            ChangeNotifierProvider<CategoriesProvider>(create: (_) => FakeCategoriesProvider([])),
            ChangeNotifierProvider<TagsProvider>(create: (_) => FakeTagsProvider([])),
            ChangeNotifierProvider<ConnectivityService>.value(value: connection),
            ChangeNotifierProvider(
              create: (_) => TransactionsProvider()..setConnectivityService(connection),
            ),
            ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
          ],
          child: MaterialApp(
            theme: SureTheme.light,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const BankSyncScope(child: WithSyncBanner(child: TransactionsTabScreen())),
          ),
        ),
      );
      // Not until it settles: a spinner may be turning
      await tester.pump(const Duration(seconds: 1));
      await body();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    }, () => client);
  }

  SyncStatus status() =>
      OfflineTransaction.fromDatabaseMap(FakeSqflite.instance.transactions.single).syncStatus;
  int uploads() => requests.where((request) => request == 'POST transactions').length;

  Future<void> pull(WidgetTester tester) async {
    await tester.fling(find.text('Bakery'), const Offset(0, 400), 1000);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('what an earlier run left is sent when the app starts', (tester) async {
    await onTab(tester, () async {
      expect(uploads(), 1);
      expect(status(), SyncStatus.synced);
    });
  });

  testWidgets('a sync answered with 401 has the session checked', (tester) async {
    refusal = jsonResponse({'error': 'unauthorized'}, 401);
    await onTab(tester, () async {
      expect(auth.checks, 1);
      expect(status(), SyncStatus.pending);
    });
  });

  testWidgets('pulling the list sends what waits before it asks the bank', (tester) async {
    isReachable = false;
    await onTab(tester, () async {
      expect(status(), SyncStatus.pending);
      expect(find.text('Sync failed'), findsOneWidget);

      isReachable = true;
      requests.clear();
      await pull(tester);
      expect(requests, ['POST transactions', 'POST presence', 'GET transactions']);
      expect(status(), SyncStatus.synced);
      expect(find.text('Synced'), findsOneWidget);
      expect(find.text('Sync failed'), findsNothing);
    });
  });

  testWidgets('pulling the list says when the server is out of reach', (tester) async {
    isReachable = false;
    await onTab(tester, () async {
      requests.clear();
      await pull(tester);
      expect(requests, ['POST transactions']);
      expect(find.text('Sync failed'), findsOneWidget);
      expect(find.text('1 change not sent yet'), findsOneWidget);
      expect(status(), SyncStatus.pending);
    });
  });

  testWidgets('what waits is sent when the app comes back', (tester) async {
    isReachable = false;
    await onTab(tester, () async {
      isReachable = true;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(status(), SyncStatus.synced);
      expect(find.text('Sync failed'), findsNothing);
    });
  });

  testWidgets('what waits is sent once when the connection is back', (tester) async {
    connection = _Connection(isOnline: false);
    await onTab(tester, () async {
      expect(find.text('You are offline'), findsOneWidget);
      expect(uploads(), 0);

      connection.restore();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(uploads(), 1);
      expect(status(), SyncStatus.synced);
      expect(find.text('You are offline'), findsNothing);
    });
  });
}
