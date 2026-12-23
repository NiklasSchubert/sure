import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/transaction_cache_prune.dart';
import 'package:sure_mobile/fork/transaction_deletion.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/transaction_splits_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/transaction_splits_service.dart';

import 'support/transfer_fixtures.dart' show FakeAccountsProvider;

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  Future<String?> getValidAccessToken() async => 'token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingTransactionsProvider extends TransactionsProvider {
  final List<String> deletedIds = [];

  @override
  Future<bool> deleteTransaction({
    required String accessToken,
    required String transactionId,
  }) async {
    deletedIds.add(transactionId);
    return true;
  }
}

const _notSplit = '{"error":"not_found","message":"Transaction is not split"}';

void main() {
  OfflineTransaction transaction({bool? splitChild}) => OfflineTransaction(
        id: 'tx_1',
        localId: 'local_tx_1',
        accountId: 'acct_1',
        name: 'Costco',
        date: '2026-06-01',
        amount: r'$100.00',
        currency: 'USD',
        nature: 'expense',
        splitParent: false,
        splitChild: splitChild,
        syncStatus: SyncStatus.synced,
      );

  late List<http.Request> lookups;
  late _RecordingTransactionsProvider transactions;
  late bool? deleted;

  Future<void> pumpAndStartDelete(
    WidgetTester tester,
    OfflineTransaction toDelete,
  ) async {
    lookups = [];
    deleted = null;
    transactions = _RecordingTransactionsProvider();
    final splits = TransactionSplitsProvider(
      service: TransactionSplitsService(
        client: MockClient((request) async {
          lookups.add(request);
          return http.Response(_notSplit, 404);
        }),
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: _FakeAuthProvider()),
          ChangeNotifierProvider<TransactionsProvider>.value(value: transactions),
          ChangeNotifierProvider<TransactionSplitsProvider>.value(value: splits),
          ChangeNotifierProvider<AccountsProvider>.value(value: FakeAccountsProvider([])),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  deleted = await confirmAndDeleteTransaction(context, toDelete);
                },
                child: const Text('start'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('start'));
    await tester.pump();
  }

  testWidgets('asks before looking anything up, then deletes', (tester) async {
    final recalculations = <String>[];
    final toDelete = transaction(splitChild: false);
    await http.runWithClient(
      () => pumpAndStartDelete(tester, toDelete),
      () => MockClient((request) async {
        recalculations.add('${request.method} ${request.url.path}');
        return http.Response('', 404);
      }),
    );

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(wasRemovedHere('tx_1'), isFalse);
    expect(lookups, isEmpty);

    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(recalculations, ['POST /api/v1/accounts/${toDelete.accountId}/recalculation']);
    expect(lookups, hasLength(1));
    expect(transactions.deletedIds, ['tx_1']);
    expect(deleted, isTrue);
    expect(wasRemovedHere('tx_1'), isTrue);
  });

  testWidgets('refuses a flagged split child without a lookup', (tester) async {
    await pumpAndStartDelete(tester, transaction(splitChild: true));

    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(lookups, isEmpty);
    expect(transactions.deletedIds, isEmpty);
    expect(deleted, isFalse);
  });
}
