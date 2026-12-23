import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/fork/transaction_transfer_section.dart';
import 'package:sure_mobile/fork/transfer_match_service.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  Future<String?> getValidAccessToken() async => 'token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingTransactionsProvider extends TransactionsProvider {
  int syncCount = 0;

  @override
  Future<void> fetchTransactions({
    required String accessToken,
    String? accountId,
    bool forceSync = false,
  }) async {
    syncCount++;
  }
}

Map<String, dynamic> _transactionJson({
  Map<String, dynamic>? transfer,
  bool transferHint = false,
  String kind = 'standard',
}) {
  return {
    'id': 'tx-1',
    'account': {'id': 'checking', 'name': 'Checking'},
    'name': 'To savings',
    'date': '2026-11-15',
    'amount': r'$250.00',
    'currency': 'USD',
    'classification': 'expense',
    'kind': kind,
    'transfer': transfer,
    'transfer_hint': transferHint,
  };
}

const _options = {
  'candidates': [
    {
      'transaction': {
        'id': 'tx-2',
        'name': 'From checking',
        'date': '2026-11-14',
        'amount': r'-$250.00',
        'amount_cents': -25000,
        'currency': 'USD',
        'account': {'id': 'savings', 'name': 'Savings'},
      },
      'days_apart': 1,
      'previously_rejected': false,
    },
  ],
  'accounts': [
    {'id': 'savings', 'name': 'Savings', 'account_type': 'depository', 'currency': 'USD'},
    {'id': 'loan', 'name': 'Car loan', 'account_type': 'loan', 'currency': 'USD'},
  ],
};

void main() {
  final transaction = OfflineTransaction(
    id: 'tx-1',
    localId: 'local-tx-1',
    accountId: 'checking',
    name: 'To savings',
    date: '2026-11-15',
    amount: r'$250.00',
    currency: 'USD',
    nature: 'expense',
    syncStatus: SyncStatus.synced,
  );

  late List<http.Request> requests;
  late _RecordingTransactionsProvider transactions;
  late int changedCount;

  Future<void> pumpSection(
    WidgetTester tester, {
    required Map<String, dynamic> recorded,
    required http.Response Function(http.Request request) respond,
    bool hideAmounts = false,
  }) async {
    TransactionMetaStore.instance.record(recorded);
    requests = [];
    changedCount = 0;
    transactions = _RecordingTransactionsProvider();
    final service = TransferMatchService(
      client: MockClient((request) async {
        requests.add(request);
        return respond(request);
      }),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: _FakeAuthProvider()),
          ChangeNotifierProvider<TransactionsProvider>.value(value: transactions),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hideAmounts)),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          home: Scaffold(
            body: TransactionTransferSection(
              transaction: transaction,
              service: service,
              onTransferChanged: () => changedCount++,
            ),
          ),
        ),
      ),
    );
  }

  String describe(http.Request request) => '${request.method} ${request.url.path}';

  testWidgets('"Not a transfer" drops the hint and keeps the page open', (tester) async {
    await pumpSection(
      tester,
      recorded: _transactionJson(transferHint: true),
      respond: (_) => http.Response(jsonEncode(_transactionJson()), 200),
    );

    await tester.tap(find.text('Not a transfer'));
    await tester.pumpAndSettle();

    expect(requests.map(describe), ['DELETE /api/v1/transactions/tx-1/transfer_match']);
    expect(find.text('Not a transfer'), findsNothing);
    expect(find.text('Match transfer'), findsOneWidget);
    expect(transactions.syncCount, 1);
    expect(changedCount, 0);
  });

  testWidgets('matches with a picked candidate', (tester) async {
    await pumpSection(
      tester,
      recorded: _transactionJson(transferHint: true),
      respond: (request) => request.method == 'GET'
          ? http.Response(jsonEncode(_options), 200)
          : http.Response(
              jsonEncode(_transactionJson(
                kind: 'funds_movement',
                transfer: {'id': 'transfer-1', 'status': 'confirmed'},
              )),
              201,
            ),
    );

    await tester.tap(find.text('Match transfer'));
    await tester.pumpAndSettle();
    expect(find.text('Savings · 1 day apart'), findsOneWidget);
    expect(find.text(r'$250.00'), findsOneWidget);
    expect(find.text('Car loan'), findsOneWidget);

    await tester.tap(find.text('From checking'));
    await tester.pumpAndSettle();

    expect(requests.map(describe), [
      'GET /api/v1/transactions/tx-1/transfer_match',
      'POST /api/v1/transactions/tx-1/transfer_match',
    ]);
    expect(jsonDecode(requests.last.body), {
      'transfer_match': {'counterpart_transaction_id': 'tx-2'},
    });
    expect(changedCount, 1);
    expect(TransactionMetaStore.instance.get('tx-1').isConfirmedTransfer, isTrue);
  });

  testWidgets('hides the amounts of the candidates with all others', (tester) async {
    await pumpSection(
      tester,
      recorded: _transactionJson(),
      respond: (_) => http.Response(jsonEncode(_options), 200),
      hideAmounts: true,
    );

    await tester.tap(find.text('Match transfer'));
    await tester.pumpAndSettle();

    expect(find.text('From checking'), findsOneWidget);
    expect(find.textContaining('250'), findsNothing);
  });

  testWidgets('books the other side in a picked account', (tester) async {
    await pumpSection(
      tester,
      recorded: _transactionJson(),
      respond: (request) => request.method == 'GET'
          ? http.Response(jsonEncode(_options), 200)
          : http.Response(jsonEncode(_transactionJson(kind: 'loan_payment')), 201),
    );

    await tester.tap(find.text('Match transfer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Car loan'));
    await tester.pumpAndSettle();

    expect(jsonDecode(requests.last.body), {
      'transfer_match': {'target_account_id': 'loan'},
    });
    expect(changedCount, 1);
  });

  testWidgets('a failed match says why and leaves the page open', (tester) async {
    await pumpSection(
      tester,
      recorded: _transactionJson(),
      respond: (request) => request.method == 'GET'
          ? http.Response(jsonEncode(_options), 200)
          : http.Response(
              jsonEncode({'error': 'validation_failed', 'message': 'Already part of a transfer'}),
              422,
            ),
    );

    await tester.tap(find.text('Match transfer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('From checking'));
    await tester.pumpAndSettle();

    expect(find.text('Already part of a transfer'), findsOneWidget);
    expect(changedCount, 0);
    expect(transactions.syncCount, 0);
  });

  testWidgets('confirms a pending auto-match', (tester) async {
    await pumpSection(
      tester,
      recorded: _transactionJson(transfer: {
        'id': 'transfer-1',
        'status': 'pending',
        'other_account': {'id': 'savings', 'name': 'Savings'},
      }),
      respond: (request) => request.method == 'PATCH'
          ? http.Response('{}', 200)
          : http.Response(
              jsonEncode(_transactionJson(
                kind: 'funds_movement',
                transfer: {'id': 'transfer-1', 'status': 'confirmed'},
              )),
              200,
            ),
    );

    expect(
      find.text('Sure matched this with a transaction in Savings. Confirm it to count it as a transfer.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(requests.map(describe), [
      'PATCH /api/v1/transfers/transfer-1',
      'GET /api/v1/transactions/tx-1',
    ]);
    expect(jsonDecode(requests.first.body), {
      'transfer': {'status': 'confirmed'},
    });
    expect(changedCount, 1);
  });

  testWidgets('rejects a pending auto-match', (tester) async {
    await pumpSection(
      tester,
      recorded: _transactionJson(transfer: {'id': 'transfer-1', 'status': 'pending'}),
      respond: (request) => request.method == 'PATCH'
          ? http.Response('', 204)
          : http.Response(jsonEncode(_transactionJson()), 200),
    );

    await tester.tap(find.text('Reject'));
    await tester.pumpAndSettle();

    expect(jsonDecode(requests.first.body), {
      'transfer': {'status': 'rejected'},
    });
    expect(changedCount, 1);
  });

  testWidgets('a transfer without a link to its other side offers nothing', (tester) async {
    await pumpSection(
      tester,
      recorded: _transactionJson(kind: 'funds_movement'),
      respond: (_) => http.Response('{}', 200),
    );

    expect(find.text('Match transfer'), findsNothing);
    expect(find.text('Confirm'), findsNothing);
    expect(requests, isEmpty);
  });
}
