import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/downloaded_accounts.dart';
import 'package:sure_mobile/fork/sync_banner_controller.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/models/user.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/chat_provider.dart';
import 'package:sure_mobile/providers/merchants_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/theme_provider.dart';
import 'package:sure_mobile/providers/transaction_splits_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/main_navigation_screen.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/services/preferences_service.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../../support/category_fakes.dart';
import '../../support/fake_sqflite.dart';
import '../../support/merchant_fakes.dart';
import '../../support/tag_fakes.dart';
import 'transfer_fixtures.dart';

class TabsAuthProvider extends FakeAuthProvider {
  @override
  final bool isIntroLayout;

  TabsAuthProvider({this.isIntroLayout = false}) {
    user = User(
      id: 'user',
      email: 'jane@example.com',
      firstName: 'Jane',
      uiLayout: isIntroLayout ? 'intro' : 'dashboard',
      aiEnabled: true,
    );
  }

  @override
  bool get aiEnabled => true;
}

class TabsAccountsProvider extends FakeAccountsProvider {
  TabsAccountsProvider() : super([account('checking'), account('savings')]);

  @override
  bool get isBalanceSheetStale => false;
  @override
  String? get netWorthFormatted => '€1,234.00';
  @override
  String? get familyCurrency => 'EUR';
  @override
  Map<String, double> get assetTotalsByCurrency => {'EUR': 1500};
  @override
  Map<String, double> get liabilityTotalsByCurrency => {'EUR': 266};

  @override
  Future<bool> fetchAccounts({required String accessToken, bool forceSync = false}) async => true;
}

class _Transactions extends FakeTransactionsProvider {
  _Transactions() : super([]);

  @override
  bool get isLoading => false;
  @override
  List<Transaction> get transactions => const [];
  @override
  String? get error => null;
}

/// Call it in `setUpAll`: what these stores load outside a widget test, no test
/// has to wait for.
Future<void> loadTabStores() async {
  SharedPreferences.setMockInitialValues({});
  await TransactionMetaStore.instance.load();
  await DownloadedAccounts.instance.load();
  DownloadedAccounts.instance.add(null);
}

void resetTabStorage() {
  FakeSqflite.install();
  SharedPreferences.setMockInitialValues({});
  PreferencesService.resetForTest();
  FlutterSecureStorage.setMockInitialValues({});
  PackageInfo.setMockInitialValues(
    appName: 'Sure', packageName: 'sure', version: '1.0.0', buildNumber: '1', buildSignature: '', //
  );
}

/// The whole navigation with its tabs, signed in.
Future<void> pumpTabs(
  WidgetTester tester, {
  bool isIntroLayout = false,
  bool isOnline = true,
  Locale locale = const Locale('en'),
  ThemeData? theme,
}) async {
  final bankSync = BankSyncController(
    service: BankSyncService(),
    accessToken: () async => null,
    refreshData: () async {},
    isOnline: () => false,
  );
  final surePull = SurePullClock(SyncService());
  final connectivity = FakeConnectivity(isOnline: isOnline);
  final accounts = TabsAccountsProvider();
  final syncBanner = SyncBannerController(
    accounts: accounts,
    sync: SyncService(),
    connectivity: connectivity,
    transactions: ChangeNotifier(),
    syncEverything: () async {},
  );
  addTearDown(bankSync.dispose);
  addTearDown(surePull.dispose);
  addTearDown(syncBanner.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(
          value: TabsAuthProvider(isIntroLayout: isIntroLayout),
        ),
        ChangeNotifierProvider<AccountsProvider>.value(value: accounts),
        ChangeNotifierProvider<CategoriesProvider>.value(value: FakeCategoriesProvider([])),
        ChangeNotifierProvider<TagsProvider>.value(value: FakeTagsProvider([])),
        ChangeNotifierProvider<MerchantsProvider>.value(value: FakeMerchantsProvider([])),
        ChangeNotifierProvider<TransactionsProvider>.value(value: _Transactions()),
        ChangeNotifierProvider<ConnectivityService>.value(value: connectivity),
        ChangeNotifierProvider(create: (_) => ChatProvider()),
        ChangeNotifierProvider(create: (_) => TransactionSplitsProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme ?? SureTheme.light,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // As in the app, pages that are pushed lie outside of these
        home: MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: bankSync),
            ChangeNotifierProvider.value(value: surePull),
            ChangeNotifierProvider.value(value: syncBanner),
          ],
          child: const MainNavigationScreen(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await tester.pumpAndSettle();
}
