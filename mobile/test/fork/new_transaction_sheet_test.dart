import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/new_transaction_form.dart';
import 'package:sure_mobile/fork/new_transaction_sheet.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/models/transaction_tag.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';

import '../support/category_fakes.dart';
import '../support/tag_fakes.dart';
import '../support/transaction_page.dart';
import '../support/unsaved_edits.dart';
import 'support/transfer_fixtures.dart';

class _SlowTransactionsProvider extends ChangeNotifier implements TransactionsProvider {
  // Created inside the test, whose clock it has to follow
  late final creation = Completer<bool>();

  @override
  dynamic noSuchMethod(Invocation invocation) => invocation.memberName == #createTransaction
      ? creation.future
      : super.noSuchMethod(invocation);
}

void main() {
  late _SlowTransactionsProvider transactions;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    transactions = _SlowTransactionsProvider();
  });

  bool? isCreated;
  final form = find.byType(NewTransactionForm);
  final transferButton = find.byTooltip('Transfer between accounts');

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();
    expect(form, findsOneWidget);
  }

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final bankSync = BankSyncController(
      service: BankSyncService(),
      accessToken: () async => null,
      refreshData: () async {},
      isOnline: () => false,
    );
    final surePull = SurePullClock(SyncService());
    addTearDown(bankSync.dispose);
    addTearDown(surePull.dispose);
    isCreated = null;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: FakeAuthProvider()),
          ChangeNotifierProvider<ConnectivityService>.value(value: FakeConnectivity()),
          ChangeNotifierProvider<TransactionsProvider>.value(value: transactions),
          ChangeNotifierProvider<CategoriesProvider>.value(value: FakeCategoriesProvider([])),
          ChangeNotifierProvider<AccountsProvider>.value(
            value: FakeAccountsProvider([account('checking'), account('savings')]),
          ),
          ChangeNotifierProvider<TagsProvider>.value(
            value: FakeTagsProvider([])
              ..hasFetched = true
              ..tags = [TransactionTag(id: 'trip', name: 'Trip')],
          ),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // Below the navigator, where the scope sits in the app
          home: MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: bankSync),
              ChangeNotifierProvider.value(value: surePull),
            ],
            child: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async =>
                      isCreated = await showNewTransactionSheet(context, account('savings')),
                  child: const Text('add'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a new transaction can become a transfer from the same account', (tester) async {
    await pumpPage(tester);
    await openSheet(tester);

    await tester.tap(transferButton);
    await tester.pumpAndSettle();
    expect(find.text('New transfer'), findsOneWidget);
    final from = tester.widget<DropdownButton<String?>>(
      find.byWidgetPredicate((widget) => widget is DropdownButton<String?>).first,
    );
    expect(from.value, 'savings');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(isCreated, isFalse);
  });

  for (final (way, leave) in [
    ('a tap beside it', tapBesideSheet),
    ('its close button', (WidgetTester tester) => tester.tap(find.byIcon(Icons.close))),
    (
      'a swipe',
      (WidgetTester tester) => tester.fling(
            find.text('New Transaction'),
            const Offset(0, 300),
            2000,
          ),
    ),
  ]) {
    testWidgets('$way asks only when something was entered', (tester) async {
      await pumpPage(tester);
      await openSheet(tester);
      await expectNoQuestionBeforeLeaving(tester, form, leave: leave);

      await openSheet(tester);
      await enterAmount(tester, '12');
      await expectQuestionBeforeLeaving(tester, form, leave: leave);
      expect(isCreated, isFalse);
    });
  }

  testWidgets('the sheet stays open until the transaction is created', (tester) async {
    await pumpPage(tester);
    await openSheet(tester);
    await leaveUncategorized(tester);
    await enterAmount(tester, '12');
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tapBesideSheet(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(form, findsOneWidget);
    expect(discardQuestion, findsNothing);

    transactions.creation.complete(true);
    await tester.pumpAndSettle();
    expect(form, findsNothing);
    expect(discardQuestion, findsNothing);
    expect(find.text('Transaction created successfully'), findsOneWidget);
    expect(isCreated, isTrue);
  });

  testWidgets('switching to a transfer asks before the entries are lost', (tester) async {
    await pumpPage(tester);
    await openSheet(tester);
    await enterAmount(tester, '12');
    await expectQuestionBeforeLeaving(
      tester,
      find.text('New Transaction'),
      leave: (tester) => tester.tap(transferButton),
    );
    expect(find.text('New transfer'), findsOneWidget);
  });
}
