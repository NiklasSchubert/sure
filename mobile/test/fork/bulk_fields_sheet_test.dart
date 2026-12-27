import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bulk_fields_sheet.dart';
import 'package:sure_mobile/fork/managed_merchant.dart';
import 'package:sure_mobile/fork/merchant_cache.dart';
import 'package:sure_mobile/fork/transaction_edit_service.dart';
import 'package:sure_mobile/fork/transaction_figures.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/messages.dart';
import '../support/transaction_edit_fixtures.dart';
import '../support/unsaved_edits.dart';
import 'support/transfer_fixtures.dart' show FakeAuthProvider, FakeConnectivity;

OfflineTransaction _transaction(String id) => OfflineTransaction(
      id: id,
      localId: 'local-$id',
      accountId: 'checking',
      name: 'Shop $id',
      date: '2026-11-15',
      amount: '€12.50',
      amountDecimal: '12.5',
      currency: 'EUR',
      nature: 'expense',
      syncStatus: SyncStatus.synced,
    );

void main() {
  final sheetTitle = find.text('Edit 2 transactions');
  final notes = find.widgetWithText(TextField, 'Notes');
  late List<http.Request> requests;
  late FutureOr<http.Response> Function() answer;
  late bool? changed;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    await MerchantCache.instance.replace(const [ManagedMerchant(id: 'rewe', name: 'REWE')]);
    requests = [];
    changed = null;
  });

  Future<void> openSheet(WidgetTester tester, {bool isOnline = true}) async {
    final client = MockClient((request) async {
      requests.add(request);
      return answer();
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: FakeAuthProvider()),
          ChangeNotifierProvider<ConnectivityService>.value(
            value: FakeConnectivity(isOnline: isOnline),
          ),
          ChangeNotifierProvider<TransactionsProvider>.value(value: FakeTransactionsProvider([])),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => changed = await editFieldsOfTransactions(
                  context,
                  [_transaction('a'), _transaction('b')],
                  service: TransactionEditService(client: client),
                ),
                child: const Text('start'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
    expect(sheetTitle, findsOneWidget);
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('sends all that was entered and stores the answer', (tester) async {
    answer = () => jsonResponse({
          'updated_count': 1,
          'transactions': [
            {...transactionJson(date: '2026-11-03'), 'id': 'a', 'notes': 'Trip'},
            {...transactionJson(), 'id': 'b'},
          ],
        });
    await openSheet(tester);

    await tester.tap(find.text('No change').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('REWE'));
    await tester.pumpAndSettle();
    await tester.enterText(notes, ' Trip ');
    await save(tester);

    expect(requests.single.url.path, '/api/v1/transactions/bulk_update');
    expect(jsonDecode(requests.single.body), {
      'transaction_ids': ['a', 'b'],
      'date': toApiDate(DateTime.now()),
      'merchant_id': 'rewe',
      'notes': 'Trip',
    });
    expect(sheetTitle, findsNothing);
    expect(changed, isTrue);
    expectPlainMessage(tester, 'Updated 1 transaction, 1 skipped');
    expect(
      {for (final row in FakeSqflite.instance.transactions) row['server_id']: row['date']},
      {'a': '2026-11-03', 'b': '2026-11-15'},
    );
  });

  testWidgets('leaves out what was not entered', (tester) async {
    answer = () => jsonResponse({'updated_count': 2, 'transactions': <Object>[]});
    await openSheet(tester);
    expect(find.textContaining('Split transactions are skipped'), findsOneWidget);

    await save(tester);
    expect(find.text('Fill in at least one field'), findsOneWidget);
    expect(requests, isEmpty);

    await tester.enterText(notes, 'Trip');
    await save(tester);
    expect(jsonDecode(requests.single.body), {
      'transaction_ids': ['a', 'b'],
      'notes': 'Trip',
    });
  });

  for (final (reason, failing, message) in [
    (
      'an older server',
      () => http.Response('', 404),
      "Your server can't do this yet. Update it first.",
    ),
    (
      'a lost answer',
      () => throw http.ClientException('reset'),
      'The server did not confirm the change. Check the transaction before you save again.',
    ),
  ]) {
    testWidgets('$reason keeps what was entered', (tester) async {
      answer = failing;
      await openSheet(tester);
      await tester.enterText(notes, 'Trip');
      await save(tester);

      expect(find.text(message), findsOneWidget);
      expect(find.text('Trip'), findsOneWidget);
      await expectQuestionBeforeLeaving(tester, sheetTitle, leave: tapBesideSheet);
      expect(changed, isFalse);
    });
  }

  testWidgets('sends nothing while offline', (tester) async {
    await openSheet(tester, isOnline: false);
    await tester.enterText(notes, 'Trip');
    await save(tester);

    expect(find.text('Transactions can only be changed online'), findsOneWidget);
    expect(requests, isEmpty);
  });
}
