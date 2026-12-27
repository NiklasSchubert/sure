import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/bills_screen.dart';
import 'package:sure_mobile/fork/import_export_screen.dart';
import 'package:sure_mobile/fork/insights_screen.dart';
import 'package:sure_mobile/fork/recurring_screen.dart';
import 'package:sure_mobile/fork/rules_screen.dart';
import 'package:sure_mobile/fork/spending_comparison_screen.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/fork/transfer_review_screen.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/user.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/more_screen.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_list_group.dart';

import '../support/category_fakes.dart';

class _SignedOutAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  Future<String?> getValidAccessToken() async => null;

  @override
  User? get user => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late BankSyncController bankSync;
  late SurePullClock surePull;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    bankSync = BankSyncController(
      service: BankSyncService(),
      accessToken: () async => null,
      refreshData: () async {},
      isOnline: () => false,
    );
    surePull = SurePullClock(SyncService());
  });

  tearDown(() {
    bankSync.dispose();
    surePull.dispose();
  });

  Future<void> pumpMore(WidgetTester tester, {Future<void> Function()? onOpenAssistant}) {
    return tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _SignedOutAuthProvider()),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
          ChangeNotifierProvider<TransactionsProvider>(create: (_) => FakeTransactionsProvider([])),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: bankSync),
              ChangeNotifierProvider.value(value: surePull),
            ],
            child: MoreScreen(onOpenAssistant: onOpenAssistant),
          ),
        ),
      ),
    );
  }

  List<String> rowTitles(WidgetTester tester) =>
      tester.widgetList<SureListRow>(find.byType(SureListRow)).map((row) => row.title).toList();

  testWidgets('the assistant leads and the entries follow upstream\'s rows', (tester) async {
    var openedCount = 0;
    await pumpMore(tester, onOpenAssistant: () async => openedCount++);

    final titles = rowTitles(tester);
    expect(titles.first, 'Assistant');
    expect(titles.indexOf('Recurring'), greaterThan(titles.indexOf('Cash Flow')));
    const order = ['Categories', 'Tags', 'Merchants', 'Rules', 'Insights', 'Spending vs normal', 'Import and export'];
    expect(titles, containsAllInOrder(order));

    await tester.tap(find.text('Assistant'));
    expect(openedCount, 1);
  });

  testWidgets('there is no assistant row without a way to open it', (tester) async {
    await pumpMore(tester);

    expect(rowTitles(tester), isNot(contains('Assistant')));
  });

  testWidgets('an entry opens its screen', (tester) async {
    await pumpMore(tester);

    await tester.tap(find.text('Recurring'));
    await tester.pumpAndSettle();

    expect(find.byType(RecurringScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Bills opens its screen', (tester) async {
    await pumpMore(tester);

    await tester.scrollUntilVisible(find.text('Bills'), 200);
    await tester.ensureVisible(find.text('Bills'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bills'));
    await tester.pumpAndSettle();

    expect(find.byType(BillsScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (title, screen) in [
    ('Rules', RulesScreen),
    ('Auto matches', TransferReviewScreen),
    ('Insights', InsightsScreen),
    ('Spending vs normal', SpendingComparisonScreen),
    ('Import and export', ImportExportScreen),
  ]) {
    testWidgets('$title opens its screen', (tester) async {
      await pumpMore(tester);

      await tester.scrollUntilVisible(find.text(title), 200);
      await tester.ensureVisible(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();

      expect(find.byType(screen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
