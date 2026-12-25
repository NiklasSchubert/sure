import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/fork/transaction_transfer_section.dart';
import 'package:sure_mobile/fork/transfer_match_service.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_button.dart';

import '../support/feedback.dart';

import '../support/taps.dart';
import 'support/transfer_fixtures.dart' show FakeAccountsProvider, account;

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
    {'id': 'franc', 'name': 'Swiss', 'account_type': 'depository', 'currency': 'CHF'},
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
    required FutureOr<http.Response> Function(http.Request request) respond,
    bool hideAmounts = false,
    OfflineTransaction? shown,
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
          ChangeNotifierProvider<AccountsProvider>.value(
            value: FakeAccountsProvider([account('checking')]),
          ),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hideAmounts)),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: TransactionTransferSection(
              transaction: shown ?? transaction,
              service: service,
              onTransferChanged: () => changedCount++,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> choose(WidgetTester tester, String option) async {
    await tapControl(tester, find.text('Match transfer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(option));
    await tester.pumpAndSettle();
  }

  Finder inDialog(String text) =>
      find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

  Future<void> confirm(WidgetTester tester, String action) async {
    await tester.tap(inDialog(action));
    await tester.pumpAndSettle();
  }

  http.Response offerThenRefuse(http.Request request) => request.method == 'GET'
      ? http.Response(jsonEncode(_options), 200)
      : http.Response('{}', 500);

  String describe(http.Request request) => '${request.method} ${request.url.path}';

  testWidgets('"Not a transfer" drops the hint and keeps the page open', (tester) async {
    await pumpSection(
      tester,
      recorded: _transactionJson(transferHint: true),
      respond: (_) => http.Response(jsonEncode(_transactionJson()), 200),
    );

    await tapControl(tester, find.text('Not a transfer'));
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

    await tapControl(tester, find.text('Match transfer'));
    await tester.pumpAndSettle();
    expect(find.text('Savings · 1 day apart'), findsOneWidget);
    expect(find.text(r'$250.00'), findsOneWidget);
    expect(find.text('Car loan'), findsOneWidget);

    await tester.tap(find.text('From checking'));
    await tester.pumpAndSettle();
    expect(requests.map(describe), ['GET /api/v1/transactions/tx-1/transfer_match']);
    expect(inDialog('From: Account checking'), findsOneWidget);
    expect(inDialog('To savings · Nov 15, 2026'), findsOneWidget);
    expect(inDialog(r'-$250.00'), findsOneWidget);
    expect(inDialog('To: Savings'), findsOneWidget);
    expect(inDialog('From checking · Nov 14, 2026'), findsOneWidget);
    expect(inDialog(r'$250.00'), findsOneWidget);
    await confirm(tester, 'Match transfer');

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

    await tapControl(tester, find.text('Match transfer'));
    await tester.pumpAndSettle();

    expect(find.text('From checking'), findsOneWidget);
    expect(find.textContaining('250'), findsNothing);

    await tester.tap(find.text('Car loan'));
    await tester.pumpAndSettle();
    expect(inDialog(r'-$••••'), findsOneWidget);
    expect(find.textContaining('250'), findsNothing);
  });

  for (final option in ['From checking', 'Car loan']) {
    testWidgets('cancelling $option books nothing and goes back to the options', (tester) async {
      await pumpSection(tester, recorded: _transactionJson(), respond: offerThenRefuse);
      await choose(tester, option);
      await confirm(tester, 'Cancel');

      expect(requests.map(describe), ['GET /api/v1/transactions/tx-1/transfer_match']);
      expect(find.text(option), findsOneWidget);
      expect(changedCount, 0);
    });
  }

  testWidgets('says how an account in another currency is booked', (tester) async {
    await pumpSection(tester, recorded: _transactionJson(), respond: offerThenRefuse);
    await choose(tester, 'Swiss');

    expect(inDialog(r'$250.00'), findsOneWidget);
    expect(
      inDialog('It is booked in USD and converted to CHF for the balance.'),
      findsOneWidget,
    );
  });

  testWidgets('money that came in is booked as leaving the other account', (tester) async {
    final income = OfflineTransaction(
      id: 'tx-1',
      localId: 'local-tx-1',
      accountId: 'checking',
      name: 'Refill',
      date: '2026-11-15',
      amount: r'-$250.00',
      amountDecimal: '-250.0',
      currency: 'USD',
      nature: 'income',
      syncStatus: SyncStatus.synced,
    );
    await pumpSection(
      tester,
      recorded: _transactionJson(),
      respond: offerThenRefuse,
      shown: income,
    );
    await choose(tester, 'Car loan');

    expect(inDialog('From: Car loan'), findsOneWidget);
    expect(inDialog('Transfer to Account checking · Nov 15, 2026'), findsOneWidget);
    expect(inDialog(r'-$250.00'), findsOneWidget);
    expect(inDialog('To: Account checking'), findsOneWidget);
    expect(inDialog(r'$250.00'), findsOneWidget);
  });

  testWidgets('books the other side in a picked account', (tester) async {
    await pumpSection(
      tester,
      recorded: _transactionJson(),
      respond: (request) => request.method == 'GET'
          ? http.Response(jsonEncode(_options), 200)
          : http.Response(jsonEncode(_transactionJson(kind: 'loan_payment')), 201),
    );

    await choose(tester, 'Car loan');
    expect(requests.map(describe), ['GET /api/v1/transactions/tx-1/transfer_match']);
    expect(inDialog('From: Account checking'), findsOneWidget);
    expect(inDialog(r'-$250.00'), findsOneWidget);
    expect(inDialog('To: Car loan'), findsOneWidget);
    expect(inDialog('Transfer to Car loan · Nov 15, 2026'), findsOneWidget);
    expect(inDialog(r'$250.00'), findsOneWidget);
    expect(find.textContaining('creates a new transaction in Car loan'), findsOneWidget);
    expect(find.textContaining('converted'), findsNothing);
    await confirm(tester, 'Book');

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

    await choose(tester, 'From checking');
    await confirm(tester, 'Match transfer');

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

    await tapControl(tester, find.text('Confirm'));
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

    await tapControl(tester, find.text('Reject'));
    await tester.pumpAndSettle();

    expect(jsonDecode(requests.first.body), {
      'transfer': {'status': 'rejected'},
    });
    expect(changedCount, 1);
  });

  group('while a decision is on its way', () {
    final pending = _transactionJson(transfer: {'id': 'transfer-1', 'status': 'pending'});
    SureButton button(WidgetTester tester, String label) =>
        tester.widget<SureButton>(find.widgetWithText(SureButton, label));

    for (final (tapped, other, recorded) in [
      ('Confirm', 'Reject', pending),
      ('Reject', 'Confirm', pending),
      ('Not a transfer', 'Match transfer', _transactionJson(transferHint: true)),
    ]) {
      testWidgets('"$tapped" shows it, not "$other"', (tester) async {
        final answer = Completer<http.Response>();
        await pumpSection(tester, recorded: recorded, respond: (_) => answer.future);
        final onPressed = button(tester, tapped).onPressed!;
        onPressed();
        onPressed();
        await tester.pump();
        expect(button(tester, tapped).loading, isTrue);
        expect(button(tester, other).loading, isFalse);
        expect(button(tester, other).onPressed, isNull);
        expect(requests, hasLength(1));

        answer.complete(http.Response('{"error":"forbidden","message":"Not yours"}', 403));
        await tester.pumpAndSettle();
        expect(find.text('Not yours'), findsOneWidget);
        expect(button(tester, tapped).loading, isFalse);
        expect(changedCount, 0);
      });
    }

    testWidgets('leaving closes nothing else', (tester) async {
      final answer = Completer<http.Response>();
      await pumpSection(tester, recorded: pending, respond: (_) => answer.future);
      await tapControl(tester, find.text('Confirm'));
      await tester.pump();
      await leaveScreen(tester);

      answer.complete(http.Response('{}', 200));
      await tester.pumpAndSettle();
      expect(changedCount, 0);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('elsewhere'), findsOneWidget);
    });
  });

  testWidgets('options that cannot be loaded can be asked for again', (tester) async {
    FutureOr<http.Response> Function() answer = () => throw http.ClientException('offline');
    await pumpSection(tester, recorded: _transactionJson(), respond: (_) => answer());
    await tapControl(tester, find.text('Match transfer'));
    await tester.pumpAndSettle();
    expect(find.text('No connection to the server'), findsOneWidget);

    final options = Completer<http.Response>();
    answer = () => options.future;
    await tester.tap(find.text('Try Again'));
    await tester.pump();
    expect(spinnerIn<OutlinedButton>('Try Again'), findsOneWidget);

    options.complete(http.Response(jsonEncode(_options), 200));
    await tester.pumpAndSettle();
    expect(find.text('From checking'), findsOneWidget);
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
