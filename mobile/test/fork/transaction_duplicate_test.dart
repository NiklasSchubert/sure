import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/new_transaction_form.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/transaction_figures.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transaction_splits_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/transaction_edit_screen.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/recording_transactions.dart';
import '../support/tag_fakes.dart';
import '../support/transaction_edit_fixtures.dart';
import 'support/transfer_fixtures.dart';

final _food = models.Category(id: 'food', name: 'Food');

final _lunch = OfflineTransaction(
  id: 'tx',
  localId: 'local',
  accountId: 'checking',
  name: 'Lunch',
  date: '2026-11-15',
  amount: r'$12.50',
  amountDecimal: '-12.5',
  currency: 'USD',
  nature: 'income',
  notes: 'With Kim',
  categoryId: 'food',
  categoryName: 'Food',
  merchantId: 'diner',
  merchantName: 'Diner',
  tagIds: const ['trip'],
  tagNames: const ['Trip'],
  splitChild: false,
  syncStatus: SyncStatus.synced,
);

void main() {
  final duplicateButton = find.byTooltip('Duplicate');
  final form = find.byType(NewTransactionForm);
  late RecordingTransactions transactions;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    Session.reset();
    transactions = RecordingTransactions();
  });

  Future<void> onPage(
    WidgetTester tester,
    Future<void> Function() body, {
    Map<String, Object?> meta = const {'kind': 'standard', ...manualOrigin},
    List<Account>? accounts,
  }) {
    recordMeta(meta);
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return http.runWithClient(() async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: FakeAuthProvider()),
            ChangeNotifierProvider<ConnectivityService>.value(value: FakeConnectivity()),
            ChangeNotifierProvider<AccountsProvider>.value(
              value: FakeAccountsProvider(accounts ?? [account('checking'), account('yen', currency: 'JPY')]),
            ),
            ChangeNotifierProvider<CategoriesProvider>.value(
              value: FakeCategoriesProvider([])..categories = [_food],
            ),
            ChangeNotifierProvider<TagsProvider>.value(value: FakeTagsProvider([])),
            ChangeNotifierProvider<TransactionsProvider>.value(value: transactions),
            ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
            ChangeNotifierProvider(create: (_) => TransactionSplitsProvider()),
          ],
          child: MaterialApp(
            theme: SureTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TransactionEditScreen(transaction: _lunch),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await body();
    }, () => MockClient((_) async => http.Response('', 404)));
  }

  Future<void> openDuplicate(WidgetTester tester) async {
    await tester.tap(duplicateButton);
    await tester.pumpAndSettle();
    expect(form, findsOneWidget);
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.descendant(of: form, matching: find.widgetWithText(FilledButton, 'Save')));
    await tester.pumpAndSettle();
  }

  testWidgets('creates another one with everything but the date', (tester) async {
    await onPage(tester, () async {
      await openDuplicate(tester);
      expect(find.descendant(of: form, matching: find.text('With Kim')), findsOneWidget);
      await save(tester);

      expect(transactions.created, [
        {
          'accountId': 'checking',
          'name': 'Lunch',
          'date': toApiDate(DateTime.now()),
          'amount': '12.5',
          'currency': 'USD',
          'nature': 'income',
          'notes': 'With Kim',
          'categoryId': 'food',
          'categoryName': 'Food',
          'merchantId': 'diner',
          'tagIds': ['trip'],
        },
      ]);
      expect(form, findsNothing);
    });
  });

  testWidgets('takes the currency of another account it is moved to', (tester) async {
    await onPage(tester, () async {
      await openDuplicate(tester);
      final otherAccount = find.descendant(of: form, matching: find.text('Account yen'));
      await tester.ensureVisible(otherAccount);
      await tester.tap(otherAccount);
      await tester.pumpAndSettle();
      await save(tester);

      final created = transactions.created.single;
      expect((created['accountId'], created['currency']), ('yen', 'JPY'));
    });
  });

  testWidgets('is not offered for a transfer', (tester) async {
    await onPage(
      tester,
      meta: {
        'kind': 'standard',
        'transfer': {'id': 'transfer', 'status': 'pending'},
        ...manualOrigin,
      },
      () async => expect(duplicateButton, findsNothing),
    );
  });

  testWidgets('is not offered without its account', (tester) async {
    await onPage(
      tester,
      accounts: const [],
      () async => expect(duplicateButton, findsNothing),
    );
  });
}
