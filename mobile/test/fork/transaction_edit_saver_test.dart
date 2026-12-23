import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/strings/transaction_edit_strings.dart';
import 'package:sure_mobile/fork/transaction_cache_prune.dart';
import 'package:sure_mobile/fork/transaction_edit_publisher.dart';
import 'package:sure_mobile/fork/transaction_edit_saver.dart';
import 'package:sure_mobile/fork/transaction_edit_service.dart';
import 'package:sure_mobile/fork/transaction_figures.dart';
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/providers/transaction_splits_provider.dart';
import 'package:sure_mobile/services/offline_storage_service.dart';

import '../support/category_fakes.dart';
import '../support/refused_connection.dart';
import '../support/transaction_edit_fixtures.dart';
import 'support/transfer_fixtures.dart' show RecordingRecalculations;

class _FakeStorage implements OfflineStorageService {
  final rows = <String, Transaction>{};
  bool isBroken = false;

  @override
  Future<void> upsertTransactionFromServer(Transaction transaction, {String? accountId}) async {
    if (isBroken) throw StateError('broken');
    rows[transaction.id!] = transaction;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _strings = TransactionEditStrings(Locale('en'));

void main() {
  late Object refused;
  setUpAll(() async => refused = await refusedConnection());

  late _FakeStorage storage;
  late List<String> calls;
  late List<http.Request> requests;
  late TransactionFigures figures;
  late RecordingRecalculations recalculations;
  final transaction = cachedTransaction();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    recordMeta(manualOrigin);
    storage = _FakeStorage();
    calls = [];
    recalculations = RecordingRecalculations();
    requests = [];
    figures = TransactionFigures(transaction, splits: TransactionSplitsProvider());
  });
  tearDown(() => figures.dispose());

  Future<TransactionEditSaver> pumpSaver(
    WidgetTester tester,
    FutureOr<http.Response> Function(http.Request request) respond, {
    bool isOffline = false,
  }) async {
    late ScaffoldMessengerState messenger;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            messenger = ScaffoldMessenger.of(context);
            return const Scaffold();
          },
        ),
      ),
    );
    return TransactionEditSaver(
      strings: _strings,
      messenger: messenger,
      publisher: TransactionEditPublisher(
        transactionsProvider: FakeTransactionsProvider(calls),
        storage: storage,
        recalculations: recalculations,
        refreshWidgets: ({required accessToken, required changedMonth}) async =>
            calls.add('widgets from ${changedMonth.year}-${changedMonth.month}'),
      ),
      service: TransactionEditService(
        client: MockClient((request) async {
          requests.add(request);
          return respond(request);
        }),
      ),
      isOffline: () => isOffline,
    );
  }

  TransactionEdits edits({String name = 'Bakery', String? categoryId = 'food'}) => TransactionEdits(
        figures: figures,
        name: name,
        notes: '',
        categoryId: categoryId,
        merchantId: null,
        tagIds: const {},
      );

  Future<bool> save(WidgetTester tester, TransactionEditSaver saver, TransactionEdits edits) async {
    final isSaved = await saver.save(accessToken: 't', transaction: transaction, edits: edits);
    await tester.pump();
    return isSaved;
  }

  final pendingMatch = {
    ...manualOrigin,
    'kind': 'standard',
    'transfer': {'id': 'match', 'status': 'pending'},
  };

  Object? sentFields(http.Request request) => (jsonDecode(request.body) as Map)['transaction'];

  testWidgets('sends date, amount and type in one request and protects them', (tester) async {
    figures
      ..date = '2026-10-31'
      ..nature = 'income';
    figures.amountInput.text = '20,10';
    final saver = await pumpSaver(
      tester,
      (_) => jsonResponse(
        transactionJson(date: '2026-10-31', amountDecimal: '-20.1', classification: 'income'),
      ),
    );
    final revisionBefore = categoryRevision.value;

    expect(await save(tester, saver, edits()), isTrue);

    expect(requests.single.method, 'PATCH');
    expect(requests.single.url.path, '/api/v1/transactions/tx');
    expect(sentFields(requests.single), {
      'date': '2026-10-31',
      'amount': '20.1',
      'nature': 'income',
      'user_modified': true,
    });
    expect(storage.rows['tx']?.date, '2026-10-31');
    expect(storage.rows['tx']?.nature, 'income');
    expect(calls, ['widgets from 2026-10', 'reload transactions', 'sync transactions']);
    expect(categoryRevision.value, revisionBefore + 1);
    expect(recalculations.recalculated, [
      {transaction.accountId},
    ]);
    expect(find.text(_strings.saved), findsOneWidget);
  });

  testWidgets('sends only what changed, and leaves budgets alone for a new name', (tester) async {
    final saver = await pumpSaver(tester, (_) => jsonResponse(transactionJson(name: 'Baker')));
    final revisionBefore = categoryRevision.value;

    await save(tester, saver, edits(name: 'Baker'));

    expect(sentFields(requests.single), {'name': 'Baker'});
    expect(categoryRevision.value, revisionBefore);
    expect(recalculations.recalculated, isEmpty);
    expect(calls, ['reload transactions', 'sync transactions']);
  });

  testWidgets('removing the category sends null', (tester) async {
    final saver = await pumpSaver(tester, (_) => jsonResponse(transactionJson(categoryId: null)));

    await save(tester, saver, edits(categoryId: null));

    expect(sentFields(requests.single), {'category_id': null});
  });

  testWidgets('without changes there is no request', (tester) async {
    final saver = await pumpSaver(tester, (_) => jsonResponse({}, 500));

    expect(await save(tester, saver, edits()), isTrue);
    expect(requests, isEmpty);
  });

  testWidgets('offline nothing is sent', (tester) async {
    figures.date = '2026-10-31';
    final saver = await pumpSaver(tester, (_) => jsonResponse({}, 500), isOffline: true);

    expect(await save(tester, saver, edits()), isFalse);
    expect(requests, isEmpty);
    expect(find.text(_strings.offline), findsOneWidget);
  });

  testWidgets('a broken cache does not turn a saved edit into a failure', (tester) async {
    storage.isBroken = true;
    figures.date = '2026-10-31';
    final saver =
        await pumpSaver(tester, (_) => jsonResponse(transactionJson(date: '2026-10-31')));

    expect(await save(tester, saver, edits()), isTrue);
    expect(calls, contains('reload transactions'));
  });

  testWidgets('an edit made while the server is off is not looked for', (tester) async {
    figures.amountInput.text = '20';
    final saver = await pumpSaver(tester, (_) => throw refused);

    expect(await save(tester, saver, edits()), isFalse);
    expect([for (final request in requests) request.method], ['PATCH']);
    expect(find.text(_strings.neverSent), findsOneWidget);
    expect(calls, isEmpty);
  });

  group('a lost answer', () {
    for (final (description, lose) in <(String, http.Response Function())>[
      ('no answer', () => throw http.ClientException('reset')),
      ('a gateway error', () => http.Response('Bad gateway', 502)),
      ('an unreadable answer', () => http.Response('<html>', 200)),
    ]) {
      testWidgets('counts as saved when the server has the edit: $description', (tester) async {
        figures.amountInput.text = '20';
        final saver = await pumpSaver(
          tester,
          (request) => request.method == 'PATCH'
              ? lose()
              : jsonResponse(transactionJson(amountDecimal: '20.0')),
        );

        expect(await save(tester, saver, edits()), isTrue);
        expect([for (final request in requests) request.method], ['PATCH', 'GET']);
        expect(storage.rows['tx']?.amountDecimal, '20.0');
        expect(find.text(_strings.saved), findsOneWidget);
      });
    }

    testWidgets('shows what the server has when the edit is missing there', (tester) async {
      figures.amountInput.text = '20';
      final saver = await pumpSaver(
        tester,
        (request) => request.method == 'PATCH'
            ? throw http.ClientException('reset')
            : jsonResponse(transactionJson(name: 'Changed on the web')),
      );

      expect(await save(tester, saver, edits()), isFalse);
      expect(storage.rows['tx']?.name, 'Changed on the web');
      expect(find.text(_strings.saveUnconfirmed), findsOneWidget);
    });

    testWidgets('stays open when the server cannot be asked either', (tester) async {
      figures.amountInput.text = '20';
      final saver = await pumpSaver(tester, (_) => throw http.ClientException('reset'));

      expect(await save(tester, saver, edits()), isFalse);
      expect(storage.rows, isEmpty);
      expect(calls, ['sync transactions']);
      expect(recalculations.recalculated, hasLength(1));
      expect(find.text(_strings.saveUnconfirmed), findsOneWidget);
    });
  });

  group('a transfer match that appears after the amount was entered', () {
    testWidgets('before saving keeps the page open, and the rest can be saved then',
        (tester) async {
      figures
        ..date = '2026-10-31'
        ..amountInput.text = '20';
      recordMeta(pendingMatch);
      final saver = await pumpSaver(
        tester,
        (_) => jsonResponse(transactionJson(date: '2026-10-31', origin: pendingMatch)),
      );

      expect(await save(tester, saver, edits()), isFalse);
      expect(requests, isEmpty);
      expect(find.textContaining(_strings.maybePartOfTransfer), findsOneWidget);
      expect(figures.amountInput.text, figures.initialAmountInput);
      expect(figures.date, '2026-10-31');

      expect(await save(tester, saver, edits()), isTrue);
      expect(sentFields(requests.single), {'date': '2026-10-31', 'user_modified': true});
    });

    testWidgets('with the answer to a lost save is no success', (tester) async {
      figures.amountInput.text = '20';
      final saver = await pumpSaver(
        tester,
        (request) => request.method == 'PATCH'
            ? throw http.ClientException('reset')
            : jsonResponse(transactionJson(origin: pendingMatch)),
      );

      expect(await save(tester, saver, edits()), isFalse);
      expect(find.text(_strings.saved), findsNothing);
      expect(find.textContaining(_strings.maybePartOfTransfer), findsOneWidget);
    });

    testWidgets('with the answer does not hide that the save went through', (tester) async {
      figures.amountInput.text = '20';
      final saver = await pumpSaver(
        tester,
        (request) => request.method == 'PATCH'
            ? throw http.ClientException('reset')
            : jsonResponse(transactionJson(amountDecimal: '20.0', origin: pendingMatch)),
      );

      expect(await save(tester, saver, edits()), isTrue);
    });
  });

  testWidgets('a rule that changes another field does not make a lost save look failed',
      (tester) async {
    figures.amountInput.text = '20';
    final saver = await pumpSaver(
      tester,
      (request) => request.method == 'PATCH'
          ? throw http.ClientException('reset')
          : jsonResponse(transactionJson(amountDecimal: '20.0', categoryId: 'by-rule')),
    );

    expect(await save(tester, saver, edits()), isTrue);
    expect(find.text(_strings.saved), findsOneWidget);
  });

  testWidgets('going back to the old values after an unconfirmed save is sent', (tester) async {
    figures.amountInput.text = '20';
    final saver = await pumpSaver(tester, (_) => throw http.ClientException('reset'));
    expect(await save(tester, saver, edits(name: 'Baker')), isFalse);

    figures.amountInput.text = figures.initialAmountInput;
    await save(tester, saver, edits());

    final second = requests.lastWhere((request) => request.method == 'PATCH');
    expect(sentFields(second), {
      'name': 'Bakery',
      'amount': '12.5',
      'nature': 'expense',
      'user_modified': true,
    });
  });

  testWidgets('going back to the old values after a refusal sends nothing', (tester) async {
    figures.amountInput.text = '20';
    final saver = await pumpSaver(tester, (_) => jsonResponse({'error': 'forbidden'}, 403));
    expect(await save(tester, saver, edits()), isFalse);

    figures.amountInput.text = figures.initialAmountInput;
    expect(await save(tester, saver, edits()), isTrue);
    expect(requests, hasLength(1));
  });

  testWidgets('spaces around the stored name and notes are no change', (tester) async {
    final saver = await pumpSaver(tester, (_) => jsonResponse({}, 500));
    final spaced = cachedTransaction(name: ' Bakery ');

    final isSaved = await saver.save(accessToken: 't', transaction: spaced, edits: edits());

    expect(isSaved, isTrue);
    expect(requests, isEmpty);
  });

  for (final (status, code, message, reloads) in [
    (403, 'forbidden', 'This account is shared with you', false),
    (404, 'not_found', 'This transaction no longer exists', true),
    (422, 'validation_failed', 'The server says why', true),
    (401, 'unauthorized', 'Session expired', false),
  ]) {
    testWidgets('a refusal with $status is explained', (tester) async {
      figures.amountInput.text = '20';
      final saver = await pumpSaver(
        tester,
        (_) => jsonResponse({'error': code, 'message': 'The server says why'}, status),
      );

      expect(await save(tester, saver, edits()), isFalse);
      expect(requests, hasLength(1));
      expect(storage.rows, isEmpty);
      expect(calls, reloads ? ['sync transactions'] : isEmpty);
      expect(find.textContaining(message), findsOneWidget);
    });
  }

  testWidgets('an answer that comes after the deletion does not bring the row back',
      (tester) async {
    final saver = await pumpSaver(tester, (_) => jsonResponse({}, 500));
    final late = Transaction.fromJson({...transactionJson(), 'id': 'deleted'});
    rememberMerge(removedId: 'deleted', survivor: null);
    final countBefore = rememberedEditCount;

    await saver.publisher.publish(accessToken: 't', before: late, saved: late);

    expect(storage.rows, isEmpty);
    expect(calls, isEmpty);
    expect(rememberedEditCount, countBefore);
  });

  group('a sync that is already running', () {
    Transaction row(Map<String, Object?> json) => Transaction.fromJson(json);

    Future<void> finishSync(Transaction fetched, {required int editCountAtStart}) async {
      await storage.upsertTransactionFromServer(fetched);
      await pruneStaleTransactions(
        storage,
        ServerTransactionSnapshot(
          fetched: [fetched],
          reportedTotalCount: null,
          editCountAtStart: editCountAtStart,
        ),
      );
    }

    testWidgets('does not bring the old values back, a later one may', (tester) async {
      figures.date = '2026-10-31';
      final saver =
          await pumpSaver(tester, (_) => jsonResponse(transactionJson(date: '2026-10-31')));
      final countBefore = rememberedEditCount;
      await save(tester, saver, edits());

      await finishSync(row(transactionJson()), editCountAtStart: countBefore);
      expect(storage.rows['tx']?.date, '2026-10-31');

      await finishSync(
        row(transactionJson(date: '2026-10-20')),
        editCountAtStart: rememberedEditCount,
      );
      expect(storage.rows['tx']?.date, '2026-10-20');
    });
  });
}
