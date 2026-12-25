import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_scope.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/downloaded_accounts.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/sync_banner.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/dashboard_screen.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/fake_sqflite.dart';
import '../support/taps.dart';
import '../support/transaction_edit_fixtures.dart';
import 'support/transfer_fixtures.dart' show FakeAuthProvider, FakeConnectivity;

const _balanceSheetKey = 'fork.balance_sheet.v1';

final _account = {
  'id': 'giro',
  'name': 'Giro',
  'balance': '€1.00',
  'currency': 'EUR',
  'classification': 'asset',
  'account_type': 'depository',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late bool isReachable;
  late int balanceSheetStatus;
  late List<String> requests;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    Session.reset();
    DownloadedAccounts.instance.add(null);
    isReachable = true;
    balanceSheetStatus = 200;
    requests = [];
  });

  final client = MockClient((request) async {
    final path = request.url.path.split('/').last;
    requests.add(path);
    if (!isReachable) throw http.ClientException('refused');
    const page = {'page': 1, 'per_page': 100, 'total_count': 1, 'total_pages': 1};
    return switch (path) {
      'accounts' => jsonResponse({
          'accounts': [_account],
          'pagination': page,
        }),
      'balance_sheet' => jsonResponse({
          'currency': 'EUR',
          'net_worth': {'formatted': '€1,234.00'},
          'assets': {'formatted': '€1,234.00'},
          'liabilities': {'formatted': '€0.00'},
        }, balanceSheetStatus),
      'transactions' => jsonResponse({
          'transactions': <Object>[],
          'pagination': {...page, 'total_count': 0},
        }),
      _ => http.Response('', 404),
    };
  });

  AccountsProvider newProvider({bool isOnline = true}) =>
      AccountsProvider()..setConnectivityService(FakeConnectivity(isOnline: isOnline));

  Future<AccountsProvider> loaded({bool isOnline = true, bool forceSync = false}) =>
      http.runWithClient(() async {
        final provider = newProvider(isOnline: isOnline);
        await provider.fetchAccounts(accessToken: 't', forceSync: forceSync);
        return provider;
      }, () => client);

  Future<void> untilReady() async {
    while (!Session.current.isReady) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  void signIn(String apiKey) =>
      Session.follow(user: null, tokens: null, apiKey: apiKey, isResumed: false);

  group('the net worth', () {
    test('is shown as outdated after a start without the server', () async {
      final first = await loaded();
      expect((first.netWorthFormatted, first.isBalanceSheetStale), ('€1,234.00', false));
      expect(first.hasLoadFailed, isFalse);

      isReachable = false;
      final restarted = await loaded();
      expect((restarted.netWorthFormatted, restarted.isBalanceSheetStale), ('€1,234.00', true));
      expect(restarted.familyCurrency, 'EUR');
      expect(restarted.hasLoadFailed, isTrue);
      expect(restarted.errorMessage, isNull);

      final offline = await loaded(isOnline: false);
      expect((offline.netWorthFormatted, offline.isBalanceSheetStale), ('€1,234.00', true));
      expect((offline.hasLoadFailed, offline.needsReload), (false, true));
    });

    test('stays unknown when none is stored', () async {
      isReachable = false;
      final provider = await loaded();
      expect((provider.netWorthFormatted, provider.isBalanceSheetStale), (null, false));
    });

    test('is gone after signing out and never shown to someone else', () async {
      signIn('anna');
      await untilReady();
      await loaded();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(_balanceSheetKey), isTrue);

      await Session.end();
      expect(prefs.containsKey(_balanceSheetKey), isFalse);

      // As if the app was killed before it could delete it
      await prefs.setString(_balanceSheetKey, '{"net_worth":{"formatted":"€1,234.00"}}');
      isReachable = false;
      signIn('ben');
      await untilReady();
      expect((await loaded()).netWorthFormatted, isNull);
    });

    test('is gone after clearing the local data', () async {
      await loaded();
      await Session.clearLocalData();
      isReachable = false;
      expect((await loaded()).netWorthFormatted, isNull);
    });
  });

  test('a server without the balance sheet has not failed', () async {
    balanceSheetStatus = 404;
    expect((await loaded()).hasLoadFailed, isFalse);
    balanceSheetStatus = 500;
    expect((await loaded()).hasLoadFailed, isTrue);
  });

  test('failed accounts count until they are loaded themselves', () async {
    await loaded();
    await http.runWithClient(() async {
      final provider = newProvider();
      isReachable = false;
      await provider.fetchAccounts(accessToken: 't', forceSync: true);
      isReachable = true;
      await provider.fetchAccounts(accessToken: 't');
      expect(provider.hasLoadFailed, isTrue);
      await provider.fetchAccounts(accessToken: 't', forceSync: true);
      expect(provider.hasLoadFailed, isFalse);
    }, () => client);
  });

  group('the dashboard', () {
    Future<void> start(WidgetTester tester, Future<void> Function() body) {
      final connection = FakeConnectivity();
      return http.runWithClient(() async {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>(create: (_) => FakeAuthProvider()),
              ChangeNotifierProvider(create: (_) => newProvider()),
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
              home: const BankSyncScope(child: DashboardScreen()),
            ),
          ),
        );
        // Every frame, so that a banner that only flashes is caught
        for (var frame = 0; frame < 20; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (isReachable) expect(find.text('Sync failed'), findsNothing);
        }
        await body();
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(minutes: 1));
      }, () => client);
    }

    void cacheAccount() {
      FakeSqflite.instance.accounts = [_account];
      SharedPreferences.setMockInitialValues({
        _balanceSheetKey: '{"currency":"EUR","net_worth":{"formatted":"€1,234.00"}}',
      });
    }

    testWidgets('shows no banner at a normal start', (tester) async {
      cacheAccount();
      await start(tester, () async {
        expect(tester.getSize(find.byType(SyncBanner, skipOffstage: false)).height, 0);
        expect(find.text('Outdated'), findsNothing);
      });
    });

    testWidgets('says that the server is out of reach and recovers on a retry', (tester) async {
      cacheAccount();
      isReachable = false;
      await start(tester, () async {
        expect(find.text('Giro'), findsOneWidget);
        expect(find.text('Outdated'), findsOneWidget);
        expect(find.text('--'), findsOneWidget, reason: 'Only the liabilities');
        expect(find.text('Sync failed'), findsOneWidget);

        isReachable = true;
        requests.clear();
        final revision = categoryRevision.value;
        await tapControl(tester, find.text('Try Again'));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));

        expect(requests, containsAll(['transactions', 'accounts', 'balance_sheet']));
        expect(find.text('Sync failed'), findsNothing);
        expect(find.text('Outdated'), findsNothing);
        expect(categoryRevision.value, revision + 1, reason: 'The budgets load again');
      });
    });

    testWidgets('without cached accounts shows its own error only', (tester) async {
      isReachable = false;
      await start(tester, () async {
        expect(find.text('Try Again'), findsOneWidget);
        expect(find.text('Sync failed'), findsNothing);
      });
    });
  });
}
