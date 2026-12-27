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
import 'package:sure_mobile/fork/account_statement.dart';
import 'package:sure_mobile/fork/account_statements_screen.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/automatic_import.dart';
import 'package:sure_mobile/fork/automatic_imports_screen.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/budgets_tab.dart';
import 'package:sure_mobile/fork/device_locale.dart';
import 'package:sure_mobile/fork/downloaded_accounts.dart';
import 'package:sure_mobile/fork/family_export.dart';
import 'package:sure_mobile/fork/family_exports_screen.dart';
import 'package:sure_mobile/fork/import_export_screen.dart';
import 'package:sure_mobile/fork/import_setup.dart';
import 'package:sure_mobile/fork/import_setup_screen.dart';
import 'package:sure_mobile/fork/merchant_rule.dart';
import 'package:sure_mobile/fork/merchant_rule_form_screen.dart';
import 'package:sure_mobile/fork/merchant_rule_transactions_screen.dart';
import 'package:sure_mobile/fork/merchant_rules_screen.dart';
import 'package:sure_mobile/fork/new_transaction_form.dart';
import 'package:sure_mobile/fork/phone_files.dart';
import 'package:sure_mobile/fork/sync_banner_controller.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/fork/transfer_details_section.dart';
import 'package:sure_mobile/fork/transfer_form_screen.dart';
import 'package:sure_mobile/fork/transfer_service.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/models/sso_provider.dart';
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
import 'package:sure_mobile/screens/calendar_screen.dart';
import 'package:sure_mobile/screens/cash_flow_screen.dart';
import 'package:sure_mobile/screens/login_screen.dart';
import 'package:sure_mobile/screens/main_navigation_screen.dart';
import 'package:sure_mobile/screens/settings_screen.dart';
import 'package:sure_mobile/screens/transaction_edit_screen.dart';
import 'package:sure_mobile/screens/transaction_split_screen.dart';
import 'package:sure_mobile/utils/split_math.dart';
import 'package:sure_mobile/models/transaction_split.dart';
import 'package:sure_mobile/services/budgets_service.dart';
import 'package:sure_mobile/services/cash_flow_service.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/services/log_service.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_list_group.dart';

import '../support/budget_fixtures.dart';
import '../support/cash_flow_fixture.dart';
import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/merchant_fakes.dart';
import '../support/tag_fakes.dart';
import '../support/taps.dart';
import '../support/transaction_edit_fixtures.dart' show cachedTransaction, manualOrigin, recordMeta;
import '../support/transaction_page.dart';
import 'support/app_fonts.dart';
import 'support/automatic_import_fixtures.dart';
import 'support/fake_phone_files.dart';
import 'support/import_setup_fixtures.dart';
import 'support/transfer_fixtures.dart';

class _FakeAuth extends ChangeNotifier implements AuthProvider {
  @override
  Future<String?> getValidAccessToken() async => 'token';

  @override
  User? get user => null;
  @override
  bool get isIntroLayout => false;
  @override
  bool get aiEnabled => true;
  @override
  bool get isLoading => false;
  @override
  bool get showMfaInput => true;
  @override
  bool get mfaRequired => true;
  @override
  String? errorMessage;

  @override
  Future<List<SsoProvider>?> fetchSsoProviders() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts extends ChangeNotifier implements AccountsProvider {
  @override
  final accounts = [
    for (final (type, classification) in [
      ('depository', 'asset'),
      ('investment', 'asset'),
      ('other_asset', 'asset'),
      ('other_liability', 'liability'),
    ])
      Account(
        id: type,
        name: 'Konto mit einem langen Namen',
        balance: '€123,456.78',
        currency: 'EUR',
        classification: classification,
        accountType: type,
      ),
  ];

  @override
  bool get isLoading => false;
  @override
  bool get isInitializing => false;
  @override
  bool get isBalanceSheetStale => true;
  @override
  bool get hasLoadFailed => false;
  @override
  bool get needsReload => false;
  @override
  String? get errorMessage => null;
  @override
  String? get netWorthFormatted => '€123,456.78';
  @override
  String? get familyCurrency => 'EUR';
  @override
  Map<String, double> get assetTotalsByCurrency => {'EUR': 370370.34};
  @override
  Map<String, double> get liabilityTotalsByCurrency => {'EUR': 123456.78};

  @override
  Future<bool> fetchAccounts({required String accessToken, bool forceSync = false}) async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTransactions extends FakeTransactionsProvider {
  _FakeTransactions() : super([]);

  @override
  bool get isLoading => false;
  @override
  List<Transaction> get transactions => const [];
  @override
  String? get error => null;
}

class _FakeConnectivity extends ChangeNotifier implements ConnectivityService {
  @override
  final bool isOnline;

  _FakeConnectivity({required this.isOnline});

  @override
  bool get isOffline => !isOnline;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}


class _ImportService extends AutomaticImportService {
  ForkApiException? refusal = const ForkApiException(422, errorCode: 'date_format_unclear');

  _ImportService({super.client});

  // Files take real time that a widget test lacks
  @override
  Future<AutomaticImport> upload({
    required String accessToken,
    required PickedFile picked,
    required String? accountId,
    required TransferProgress onProgress,
    required TransferCancellation cancellation,
  }) async {
    if (refusal case final refusal?) throw refusal;
    return AutomaticImport.fromJson(importJson(doubledCount: 2));
  }
}

void main() {
  const germany = Locale('de', 'DE');
  late _FakeAuth auth;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await loadAppFonts();
    await TransactionMetaStore.instance.load();
    await DownloadedAccounts.instance.load();
    DownloadedAccounts.instance.add(null);
  });

  setUp(() {
    FakeSqflite.install();
    SharedPreferences.setMockInitialValues({'dashboard_group_by_type': true});
    FlutterSecureStorage.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Sure', packageName: 'am.sure.mobile', version: '1.0.0', buildNumber: '1', buildSignature: '', //
    );
    auth = _FakeAuth();
  });

  Future<void> pump(WidgetTester tester, Widget screen, {bool isOnline = true}) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher
      ..localeTestValue = germany
      ..localesTestValue = const [germany];
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await loadDeviceDateFormats();

    final bankSync = BankSyncController(
      service: BankSyncService(),
      accessToken: () async => null,
      refreshData: () async {},
      isOnline: () => false,
    );
    final surePull = SurePullClock(SyncService());
    final connectivity = _FakeConnectivity(isOnline: isOnline);
    final syncBanner = SyncBannerController(
      accounts: _FakeAccounts(),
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
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<AccountsProvider>.value(value: _FakeAccounts()),
          ChangeNotifierProvider<CategoriesProvider>.value(value: FakeCategoriesProvider([])),
          ChangeNotifierProvider<TagsProvider>.value(value: FakeTagsProvider([])),
          ChangeNotifierProvider<MerchantsProvider>.value(value: FakeMerchantsProvider([])),
          ChangeNotifierProvider<TransactionsProvider>.value(value: _FakeTransactions()),
          ChangeNotifierProvider<ConnectivityService>.value(value: connectivity),
          ChangeNotifierProvider<LogService>.value(value: LogService.instance),
          ChangeNotifierProvider(create: (_) => ChatProvider()),
          ChangeNotifierProvider(create: (_) => TransactionSplitsProvider()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
          ChangeNotifierProvider.value(value: bankSync),
          ChangeNotifierProvider.value(value: surePull),
          ChangeNotifierProvider.value(value: syncBanner),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> scrollThrough(WidgetTester tester) async {
    for (var step = 0; step < 6; step++) {
      final lists = find.byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical).hitTestable();
      if (lists.evaluate().isEmpty) return;
      await tester.drag(lists.first, const Offset(0, -400), warnIfMissed: false);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('the tabs', (tester) async {
    await pump(tester, const MainNavigationScreen(), isOnline: false);
    expect(find.text('Nettovermögen'), findsOneWidget);
    expect(find.text('Veraltet'), findsOneWidget);
    expect(find.text('123.456,78\u00a0€'), findsWidgets);
    expect(find.text('370.370\u00a0€'), findsOneWidget);
    expect(find.textContaining('123,456'), findsNothing);
    expect(find.text('Du bist offline'), findsWidgets);
    await scrollThrough(tester);

    for (final tab in ['Transaktionen', 'Budgets', 'Mehr']) {
      final label = find.descendant(of: find.byType(NavigationBar), matching: find.text(tab));
      await tester.tap(label);
      await tester.pumpAndSettle();
      await scrollThrough(tester);
    }
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.text('Darstellung'),
      find.byType(SettingsScreen),
      const Offset(0, -100),
    );
    await scrollThrough(tester);
  });

  testWidgets('leaving the transactions tab closes the keyboard for good', (tester) async {
    Future<void> openTab(String tab) async {
      final label = find.descendant(of: find.byType(NavigationBar), matching: find.text(tab));
      await tester.tap(label);
      await tester.pumpAndSettle();
    }

    await pump(tester, const MainNavigationScreen());
    await openTab('Transaktionen');
    await tester.tap(find.byTooltip('Transaktionen suchen'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);

    await openTab('Mehr');
    expect(tester.testTextInput.isVisible, isFalse);

    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(NavigationBar)),
        builder: (_) => const AlertDialog(content: Text('Dialog')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Dialog'), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);

    await openTab('Transaktionen');
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('every screen of More', (tester) async {
    await pump(tester, const MainNavigationScreen());
    await tester.tap(find.text('Mehr'));
    await tester.pumpAndSettle();
    final titles = tester
        .widgetList<SureListRow>(find.byType(SureListRow))
        .map((row) => row.title)
        .toSet();
    expect(titles, containsAll(['Assistent', 'Kontokalender', 'Cashflow', 'Kategorien']));

    for (final title in titles) {
      final row = find.widgetWithText(SureListRow, title);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      // Some keep a spinner turning
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull, reason: title);

      final add = find.byWidgetPredicate(
        (widget) => widget is Icon && widget.icon == Icons.add,
      ).hitTestable();
      if (add.evaluate().isNotEmpty) {
        await tester.tap(add.first);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull, reason: '$title, adding one');
      }

      tester.state<NavigatorState>(find.byType(Navigator).first).popUntil((route) => route.isFirst);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets('a budget', (tester) async {
    await pump(
      tester,
      BudgetsTab(
        service: BudgetsService(client: budgetsMockClient()),
        clock: () => DateTime(2026, 10, 19),
        accessTokenLoader: () async => 'token',
      ),
    );

    expect(find.text('Oktober 2026'), findsOneWidget);
    expect(find.textContaining('2.000,00'), findsWidgets);
    expect(find.textContaining('2,000.00'), findsNothing);
    expect(find.text('Budgetiert'), findsOneWidget);
    await scrollThrough(tester);
  });

  testWidgets('the cash flow', (tester) async {
    await pump(
      tester,
      CashFlowScreen(
        service: CashFlowService(
          client: MockClient(
            (request) async => http.Response.bytes(
              utf8.encode(
                request.url.path.endsWith('family_settings') ? '{"month_start_day":1}' : cashFlowSankeyFixture,
              ),
              200,
            ),
          ),
        ),
        accessTokenLoader: (_) async => 'token',
        clock: () => DateTime(2026, 10, 19),
      ),
    );

    expect(find.text('Nettoersparnis'), findsOneWidget);
    expect(find.textContaining('US\$'), findsWidgets);
    await scrollThrough(tester);
  });

  testWidgets('the calendar', (tester) async {
    await pump(tester, const CalendarScreen());

    expect(find.text('Kontotyp'), findsOneWidget);
    expect(find.text('+0,00\u00a0€'), findsOneWidget);
    final weekdays = [
      for (final day in ['M', 'F', 'S']) tester.getCenter(find.text(day).first).dx,
    ];
    expect(weekdays, orderedEquals([...weekdays]..sort()), reason: 'A week starts on Monday');
    expect(find.text('S'), findsNWidgets(2));
    final now = DateTime.now();
    final firstMonday = List.generate(7, (day) => DateTime(now.year, now.month, day + 1))
        .firstWhere((date) => date.weekday == DateTime.monday);
    expect(
      tester.getCenter(find.text('${firstMonday.day}')).dx,
      closeTo(tester.getCenter(find.text('M').first).dx, 1),
    );
  });

  testWidgets('a new transaction', (tester) async {
    await pump(tester, Scaffold(body: NewTransactionForm(account: _FakeAccounts().accounts.first)));

    expect(find.text('Neue Transaktion'), findsOneWidget);
    expect(find.text('0\u00a0€'), findsOneWidget);
    expect(find.text('Kategorie wählen'), findsOneWidget);
    await enterAmount(tester, '1234,5');
    expect(find.text('1.234,50\u00a0€'), findsOneWidget);
    await scrollThrough(tester);
  });

  Future<void> showAll(WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 2000);
    await tester.pumpAndSettle();
  }

  testWidgets('a split', (tester) async {
    SplitEditorTarget target(String amount, String currency) => SplitEditorTarget(
          transactionId: 'tx',
          accountId: 'depository',
          name: 'Einkauf',
          date: '2026-12-22',
          currency: currency,
          amountUnits: SplitMath.parseUnits(amount)!,
        );

    await pump(tester, TransactionSplitScreen(target: target('1099.9', 'USD')));
    await showAll(tester);
    expect(find.text('22. Dez. 2026'), findsOneWidget);
    expect(find.text('1.099,90\u00a0US\$'), findsNWidgets(2));
    expect(find.text('0,00'), findsWidgets);

    await tester.enterText(find.byType(TextFormField).at(1), '99,90');
    await tester.pump();
    expect(find.text('1.000,00\u00a0US\$'), findsOneWidget);

    await pump(tester, TransactionSplitScreen(key: UniqueKey(), target: target('1500', 'HUF')));
    await showAll(tester);
    expect(find.text('1.500\u00a0Ft'), findsNWidgets(2));
    expect(find.text('0'), findsWidgets);
  });

  testWidgets('a split keeps the amounts of its parts', (tester) async {
    Map<String, Object> part(String name) => {
          'id': name,
          'name': name,
          'date': '2026-12-22',
          'amount': '1.500',
          'amount_decimal': '1.5',
          'currency': 'KWD',
          'classification': 'expense',
          'account_id': 'depository',
        };

    await pump(
      tester,
      TransactionSplitScreen(
        target: SplitEditorTarget(
          transactionId: 'tx',
          accountId: 'depository',
          name: 'Einkauf',
          date: '2026-12-22',
          currency: 'KWD',
          amountUnits: SplitMath.parseUnits('3')!,
        ),
        existing: TransactionSplit.fromJson({
          'transaction_id': 'tx',
          'amount_decimal': '3.0',
          'currency': 'KWD',
          'children': [part('Brot'), part('Milch')],
        }),
      ),
    );

    await showAll(tester);
    expect(find.text('1,500'), findsNWidgets(2));
    expect(find.text('0,000\u00a0KWD'), findsOneWidget);
  });

  testWidgets('a new transfer', (tester) async {
    await pump(tester, const TransferFormScreen(fromAccountId: 'depository'));

    expect(find.text('Neue Überweisung'), findsOneWidget);
    await tester.ensureVisible(find.text('Bankgebühren'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bankgebühren'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Prüfe die markierten Felder'), findsOneWidget);
    await scrollThrough(tester);
  });

  testWidgets('a transfer and its removal', (tester) async {
    await pump(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: TransferDetailsSection(
            transactionId: 'transfer-out',
            transferId: 'transfer',
            onTransactionChanged: () {},
            service: TransferService(
              client: MockClient(
                (_) async => http.Response.bytes(
                  utf8.encode(jsonEncode(transferDetailsJson(hasFee: true, takesCategory: true, notes: 'Miete'))),
                  200,
                ),
              ),
            ),
            publisher: RecordingTransferPublisher(),
            recalculations: RecordingRecalculations(),
          ),
        ),
      ),
    );

    expect(find.text('Nicht kategorisiert'), findsOneWidget);
    expect(find.text('Überweisung entfernen'), findsOneWidget);
    await tapControl(tester, find.text('Überweisung entfernen'));
    await tester.pumpAndSettle();
    expect(find.text('Überweisung entfernen?'), findsOneWidget);
  });

  Object answerOfImports(http.Request request) => switch (request.url.path) {
        '/api/v1/imports' => {
            'data': [
              {'id': 'imp', 'status': 'revert_failed', 'created_at': '2026-05-04T12:00:00Z', 'rows_count': 1234},
            ],
          },
        '/api/v1/family_exports' => {
            'data': [
              for (final status in ['completed', 'failed', 'processing'])
                {
                  'id': status,
                  'status': status,
                  'filename': 'sure_export_20260504_120000.zip',
                  'downloadable': status == 'completed',
                  'file': {'byte_size': 2097152},
                  'created_at': '2026-05-04T12:00:00Z',
                  'updated_at': '2026-05-04T12:00:00Z',
                },
            ],
          },
        '/api/v1/account_statements' => {
            'data': [
              for (final account in [null, 'Gemeinsames Haushaltskonto'])
                {
                  'id': 'statement-$account',
                  'filename': 'Kontoauszug_2026_04_Gemeinsames_Haushaltskonto.pdf',
                  'content_type': 'application/pdf',
                  'byte_size': 2048,
                  'review_status': account == null ? 'unmatched' : 'linked',
                  'period_start_on': '2026-04-01',
                  'period_end_on': '2026-04-30',
                  'currency': 'EUR',
                  'opening_balance': '-123456.78',
                  'closing_balance': '123456.78',
                  'account': account == null ? null : {'id': 'a', 'name': account},
                  'suggested_account': account == null ? {'id': 'a', 'name': 'Gemeinsames Haushaltskonto'} : null,
                },
            ],
          },
        _ => {'data': importJson(doubledCount: 2)},
      };
  http.Client importServer() => MockClient(
        (request) async => http.Response.bytes(utf8.encode(jsonEncode(answerOfImports(request))), 200),
      );

  // Some keep a spinner turning
  Future<void> settleABit(WidgetTester tester) async {
    for (var step = 0; step < 4; step++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  testWidgets('import and export, with every action on an entry', (tester) async {
    await pump(tester, const ImportExportScreen());
    expect(find.text('Import und Export'), findsOneWidget);

    final menuButton = find.byWidgetPredicate((widget) => widget is PopupMenuButton);
    final statement = find.widgetWithText(ListTile, 'Kontoauszug_2026_04_Gemeinsames_Haushaltskonto.pdf');
    for (final (screen, title, entries) in [
      (FamilyExportsScreen(service: FamilyExportService(client: importServer())), 'Exporte', menuButton),
      (
        AccountStatementsScreen(service: AccountStatementService(client: importServer())),
        'Kontoauszug-Tresor',
        statement,
      ),
    ]) {
      tester.state<NavigatorState>(find.byType(Navigator).first).push(
            MaterialPageRoute<void>(builder: (_) => screen),
          );
      await settleABit(tester);
      expect(find.text(title), findsWidgets);

      expect(entries, findsAtLeast(2));
      for (var index = 0; index < entries.evaluate().length; index++) {
        await tester.ensureVisible(entries.at(index));
        await settleABit(tester);
        await tester.tap(entries.at(index));
        await settleABit(tester);
        expect(find.textContaining(RegExp('[Ll]öschen|Als fehlgeschlagen markieren|Öffnen')), findsWidgets);
        expect(tester.takeException(), isNull, reason: '$title, entry $index');
        await tester.tapAt(const Offset(5, 5));
        await settleABit(tester);
      }
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settleABit(tester);
    }
  });

  testWidgets('a refused import file, then the preview of another', (tester) async {
    final service = _ImportService(client: importServer());
    await pump(
      tester,
      AutomaticImportsScreen(
        service: service,
        setupService: ImportSetupService(
          client: MockClient((_) async => http.Response('', 404)),
        ),
        files: FakePhoneFiles(picked: pickedFile('a.csv')),
      ),
    );
    Future<void> chooseTransactions() async {
      await tester.tap(find.text('Neuer Import'));
      await settleABit(tester);
      await tester.tap(find.text('Transaktionen'));
      await settleABit(tester);
    }

    expect(find.textContaining('Rückgängig machen fehlgeschlagen'), findsOneWidget);

    await chooseTransactions();
    expect(find.text('Für diese Datei brauchst du den Browser'), findsOneWidget);
    expect(find.textContaining('Ihre Datumsangaben sind mehrdeutig'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await settleABit(tester);

    service.refusal = null;
    await chooseTransactions();
    expect(find.text('2 Transaktionen wird es doppelt geben'), findsOneWidget);
    await tester.tap(find.text('Importieren'));
    await settleABit(tester);
    expect(find.text('Trotzdem importieren'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await settleABit(tester);
    await scrollThrough(tester);
  });

  testWidgets('setting up an import, from its columns to the categories', (tester) async {
    Object answerOf(http.Request request) => switch (request.url.path) {
          '/api/v1/imports/imp/setup/mappings' => {
              'data': [
                {'id': 'm', 'value': 'Essen', 'rows_count': 2, 'create': true, 'open': false},
              ],
              'meta': {'total_pages': 1, 'creates_records': true, 'options': <Object>[]},
            },
          '/api/v1/imports/imp/setup/rows' => {'data': <Object>[], 'meta': {'total_pages': 1}},
          _ => {
              'data': setupJson(
                rowsCount: request.method == 'PATCH' ? 1234 : 0,
                mappingSteps: [stepJson('categories')],
              ),
            },
        };
    final client = MockClient(
      (request) async => http.Response.bytes(utf8.encode(jsonEncode(answerOf(request))), 200),
    );
    await pump(
      tester,
      ImportSetupScreen(id: 'imp', service: ImportSetupService(client: client)),
    );
    await settleABit(tester);

    for (final (question, choice) in [
      ('Sind das die Spalten deiner Datei?', null),
      ('In welcher Spalte steht das: Datum?', 'Buchungstag'),
      ('In welcher Spalte steht das: Betrag?', 'Betrag'),
      ('Wie sind die Zahlen geschrieben?', '1.234,56'),
      ('Wie zeigt die Datei Einnahmen und Ausgaben?', 'Das steht in einer anderen Spalte'),
      ('Welche Spalte unterscheidet Einnahmen und Ausgaben?', 'Art'),
      ('Wähl einen ihrer Werte', 'H'),
      ('Wofür steht „H“?', 'Einnahme'),
      ('Zeilen prüfen', null),
      ('Welche Kategorien werden daraus?', null),
    ]) {
      expect(find.text(question), findsOneWidget);
      if (choice != null) {
        await tester.tap(find.text(choice));
        await settleABit(tester);
      }
      await scrollThrough(tester);
      if (question == 'Welche Kategorien werden daraus?') break;
      await tester.tap(find.text('Weiter'));
      await settleABit(tester);
    }
    await tester.tap(find.text('Essen'));
    await settleABit(tester);
    expect(find.text('Leer lassen'), findsOneWidget);
  });

  testWidgets('a transaction with its budget switches', (tester) async {
    recordMeta({...manualOrigin, 'kind': 'standard'});
    await pump(tester, TransactionEditScreen(transaction: cachedTransaction()));

    await tester.scrollUntilVisible(
      find.text('Einmalige Ausgabe'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Einmalige Ausgabe'), findsOneWidget);
    await scrollThrough(tester);
  });

  testWidgets('rules that merge merchants, with their form and preview', (tester) async {
    const rule = {
      'id': 'rule',
      'match_kind': 'starts_with',
      'name': 'Stadtwerke Musterhausen Abschlagszahlung',
      'origin': 'merge',
      'merchant': {'id': 'works', 'name': 'Stadtwerke Musterhausen GmbH & Co. KG'},
    };
    final service = MerchantRuleService(
      client: MockClient((request) async {
        final isPreview = request.url.path.endsWith('/existing_transactions');
        return http.Response(
          jsonEncode(
            isPreview
                ? {
                    'matching_count': 120,
                    'matched_count': 12,
                    'transactions': [
                      {
                        'id': 'tx',
                        'name': 'Stadtwerke Musterhausen Abschlagszahlung November',
                        'date': '2026-11-15',
                        'amount_cents': 12345678,
                        'currency': 'EUR',
                        'merchant_name': null,
                      },
                    ],
                  }
                : {
                    'can_change': true,
                    'merchant_aliases': [rule],
                  },
          ),
          200,
        );
      }),
    );
    await pump(tester, MerchantRulesScreen(merchants: const [], service: service));
    expect(find.text('Automatisch zusammenführen'), findsWidgets);
    await scrollThrough(tester);

    for (final (screen, text) in <(Widget, String)>[
      (
        MerchantRuleFormScreen(
          rule: MerchantRule.fromJson(rule),
          merchants: const [],
          onSave: (_) async => MerchantRule.fromJson(rule),
        ),
        'Regel bearbeiten',
      ),
      (
        MerchantRuleTransactionsScreen(
          rule: MerchantRule.fromJson(rule),
          service: service,
          onTransactionsChanged: (_) {},
        ),
        '120 Transaktionen ändern',
      ),
    ]) {
      await pump(tester, screen);
      await settleABit(tester);
      expect(find.text(text), findsWidgets);
      await scrollThrough(tester);
    }
  });

  testWidgets('signing in, with an error', (tester) async {
    auth.errorMessage = 'Invalid email or password';
    await pump(tester, const LoginScreen());

    expect(find.text('Ungültige E-Mail-Adresse oder falsches Passwort'), findsOneWidget);
    expect(find.text('Bestätigungscode'), findsOneWidget);
    await scrollThrough(tester);
  });
}
