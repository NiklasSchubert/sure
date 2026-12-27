import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_order.dart';
import 'package:sure_mobile/fork/accounts_manage_screen.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/insights_dashboard_card.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/dashboard_screen.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/account_card.dart';
import 'package:sure_mobile/widgets/currency_filter.dart';
import 'package:sure_mobile/widgets/net_worth_card.dart';
import 'package:sure_mobile/widgets/sure_card.dart';

import '../support/category_fakes.dart';
import '../support/insight_fixtures.dart';
import '../support/transaction_edit_fixtures.dart' show jsonResponse;
import 'support/app_fonts.dart';
import 'support/phone_harness.dart';
import 'support/transfer_fixtures.dart' show FakeConnectivity;

class _Accounts extends ChangeNotifier implements AccountsProvider {
  @override
  final accounts = [
    for (final currency in ['EUR', 'USD'])
      Account(
        id: currency,
        name: 'A joint account whose name does not fit',
        balance: '€123,456.78',
        currency: currency,
        classification: 'asset',
        accountType: 'depository',
      ),
  ];

  @override
  bool get isLoading => false;
  @override
  bool get isInitializing => false;
  @override
  bool get isBalanceSheetStale => false;
  @override
  String? get errorMessage => null;
  @override
  String? get netWorthFormatted => '€123,456.78';
  @override
  String? get familyCurrency => 'EUR';
  @override
  Map<String, double> get assetTotalsByCurrency => {'EUR': 123456.78};
  @override
  Map<String, double> get liabilityTotalsByCurrency => {};

  @override
  Future<bool> fetchAccounts({required String accessToken, bool forceSync = false}) async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Transactions extends FakeTransactionsProvider {
  _Transactions() : super([]);

  @override
  bool get isLoading => false;
  @override
  List<Transaction> get transactions => const [];
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // The dashboard's feed outlives a test, and its client with it
  var servedInsights = <Object>[];

  Future<void> pumpDashboard(WidgetTester tester, {required List<Object> insights}) async {
    servedInsights = insights;
    usePhone(tester);
    final bankSync = BankSyncController(
      service: BankSyncService(),
      accessToken: () async => null,
      refreshData: () async {},
      isOnline: () => false,
    );
    final surePull = SurePullClock(SyncService());
    addTearDown(bankSync.dispose);
    addTearDown(surePull.dispose);

    await http.runWithClient(
      () => tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: SignedInAuthProvider()),
            ChangeNotifierProvider<AccountsProvider>.value(value: _Accounts()),
            ChangeNotifierProvider<TransactionsProvider>.value(value: _Transactions()),
            ChangeNotifierProvider<ConnectivityService>.value(value: FakeConnectivity()),
            ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
            ChangeNotifierProvider.value(value: bankSync),
            ChangeNotifierProvider.value(value: surePull),
          ],
          child: MaterialApp(
            theme: SureTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const DashboardScreen(),
          ),
        ),
      ),
      () => MockClient(
        (_) async => jsonResponse({
          'insights': servedInsights,
          'pagination': {
            'page': 1,
            'per_page': 25,
            'total_count': servedInsights.length,
            'total_pages': 1,
          },
        }),
      ),
    );
    await tester.pumpAndSettle();
  }

  Rect chromeOf(WidgetTester tester, Finder card) => tester.getRect(
        find.descendant(of: card, matching: find.byType(DecoratedBox)).first,
      );

  Rect chipsOf(WidgetTester tester) => tester.getRect(
        find.descendant(of: find.byType(CurrencyFilter), matching: find.byType(ListView)),
      );

  Rect netWorthOf(WidgetTester tester) => tester.getRect(
        find.descendant(
          of: find.byKey(const ValueKey('netWorthCardChrome')),
          matching: find.byType(DecoratedBox),
        ).first,
      );

  void expectChipsToAccounts(WidgetTester tester) {
    final header = tester.getRect(find.byType(AccountsHeader));
    final firstAccount = chromeOf(tester, find.byType(AccountCard).first);
    expect(header.top - chipsOf(tester).bottom, 8);
    expect(firstAccount.top, header.bottom);
  }

  testWidgets('the currencies keep their distance from the insights', (tester) async {
    await pumpDashboard(tester, insights: [insightJson('1')]);
    final insights = chromeOf(
      tester,
      find.descendant(of: find.byType(InsightsDashboardCard), matching: find.byType(SureCard)),
    );

    expect(insights.top - netWorthOf(tester).bottom, 12);
    expect(chipsOf(tester).top - insights.bottom, 8);
    expectChipsToAccounts(tester);
  });

  testWidgets('the currencies keep the same distance without insights', (tester) async {
    await pumpDashboard(tester, insights: []);

    expect(find.byType(NetWorthCard), findsOneWidget);
    expect(chipsOf(tester).top - netWorthOf(tester).bottom, 8);
    expectChipsToAccounts(tester);
  });

  testWidgets("the accounts stand in the user's own order", (tester) async {
    await pumpDashboard(tester, insights: []);
    List<String> shown() => [
          for (final card in tester.widgetList<AccountCard>(find.byType(AccountCard)))
            card.account.id,
        ];
    expect(shown(), ['EUR', 'USD']);

    await AccountOrder.instance.replace((isManual: true, accountIds: ['USD', 'EUR']));
    await tester.pumpAndSettle();
    expect(shown(), ['USD', 'EUR']);
    AccountOrder.instance.clear();
  });

  testWidgets('a long account name keeps clear of its balance', (tester) async {
    await pumpDashboard(tester, insights: []);
    final card = find.byType(AccountCard).first;

    final name = tester.getRect(
      find.descendant(of: card, matching: find.textContaining('A joint account')),
    );
    final balance = tester.getRect(
      find.descendant(of: card, matching: find.textContaining('123,456.78')),
    );
    expect(balance.left - name.right, 12);
  });
}
