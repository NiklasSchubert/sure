import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/transaction_cache_prune.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/fork/transfer_publisher.dart';
import 'package:sure_mobile/fork/transfer_service.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/offline_storage_service.dart';

import 'support/transfer_fixtures.dart';

class _FakeStorage implements OfflineStorageService {
  final rows = <String, Transaction>{};
  bool isBroken = false;

  @override
  Future<List<OfflineTransaction>> getTransactions({String? accountId}) async => [
        for (final row in rows.values) OfflineTransaction.fromTransaction(row, localId: row.id!),
      ];

  @override
  Future<void> deleteTransactions(Iterable<String> localIds) async =>
      localIds.toList().forEach(rows.remove);

  @override
  Future<void> deleteTransactionByServerId(String serverId) async => rows.remove(serverId);

  @override
  Future<void> upsertTransactionFromServer(Transaction transaction, {String? accountId}) async {
    if (isBroken) throw StateError('broken');
    rows[transaction.id!] = transaction;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTransactions extends ChangeNotifier implements TransactionsProvider {
  final List<String> calls;

  _FakeTransactions(this.calls);

  @override
  Future<void> fetchTransactions({
    required String accessToken,
    String? accountId,
    bool forceSync = false,
  }) async =>
      calls.add(forceSync ? 'sync transactions' : 'show transactions');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late List<String> calls;
  late _FakeStorage storage;
  late TransferPublisher publisher;
  var transferCount = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls = [];
    storage = _FakeStorage();
    publisher = TransferPublisher(transactions: _FakeTransactions(calls), storage: storage);
  });

  // The stores remember ended transfers, so every test needs one of its own
  TransferDetails newTransfer() =>
      TransferDetails.fromJson(transferDetailsJson(id: 'publish-${transferCount++}'));

  /// What a sync does at its end, after writing [fetched] to the cache.
  Future<void> finishSync(List<Transaction> fetched, {required int editCountAtStart}) async {
    for (final row in fetched) {
      await storage.upsertTransactionFromServer(row);
    }
    await pruneStaleTransactions(
      storage,
      ServerTransactionSnapshot(
        fetched: fetched,
        reportedTotalCount: fetched.length,
        editCountAtStart: editCountAtStart,
      ),
    );
  }

  test('shows both halves before the server is asked again, and budgets reload', () async {
    final revision = categoryRevision.value;
    final details = newTransfer();

    await publisher.publish(accessToken: 't', details: details);

    expect(storage.rows.keys, ['${details.id}-out', '${details.id}-in']);
    expect(calls, ['show transactions', 'sync transactions']);
    expect(categoryRevision.value, revision + 1);
  });

  test('a review ends the rejected matches and loads everything again', () async {
    final revision = categoryRevision.value;
    for (final id in ['rejected', 'confirmed']) {
      TransactionMetaStore.instance.record({
        'id': '$id-out',
        'kind': 'standard',
        'transfer': {'id': id, 'status': 'pending'},
      });
    }

    await publisher.publishReview(accessToken: 't', endedIds: ['rejected']);

    expect(TransactionMetaStore.instance.get('rejected-out').transferId, isNull);
    expect(TransactionMetaStore.instance.get('confirmed-out').transferId, 'confirmed');
    expect(calls, ['show transactions', 'sync transactions']);
    expect(categoryRevision.value, revision + 1);
  });

  test('a broken cache does not stop the rest', () async {
    storage.isBroken = true;
    await publisher.publish(accessToken: 't', details: newTransfer());

    expect(calls, ['show transactions', 'sync transactions']);
  });

  test('a sync that started before the transfer does not drop it from the cache', () async {
    final countBefore = rememberedEditCount;
    await publisher.publish(accessToken: 't', details: newTransfer());

    await finishSync([], editCountAtStart: countBefore);
    expect(storage.rows, hasLength(2));

    // A sync that started later knows better
    await finishSync([], editCountAtStart: rememberedEditCount);
    expect(storage.rows, isEmpty);
  });

  test('a sync that started before a change to both halves does not undo it', () async {
    Transaction half(TransferDetails details, String side, {required String category}) =>
        Transaction.fromJson({
          ...transactionJson('${details.id}-$side'),
          'category': {'id': category, 'name': category},
        });
    final details = newTransfer();
    await publisher.publish(accessToken: 't', details: details);
    final countBefore = rememberedEditCount;

    await publisher.publishRemoval(
      accessToken: 't',
      transferId: details.id,
      removal: TransferRemoval(
        transactions: [for (final side in ['out', 'in']) half(details, side, category: 'new')],
        removedTransactionIds: const [],
      ),
    );
    await finishSync(
      [for (final side in ['out', 'in']) half(details, side, category: 'old')],
      editCountAtStart: countBefore,
    );

    expect([for (final row in storage.rows.values) row.categoryId], ['new', 'new']);
  });

  test('a removal drops the fee and frees both halves for good', () async {
    final details = newTransfer();
    await publisher.publish(accessToken: 't', details: details);
    final feeId = '${details.id}-fee';
    storage.rows[feeId] = Transaction.fromJson(transactionJson(feeId));

    await publisher.publishRemoval(
      accessToken: 't',
      transferId: details.id,
      removal: TransferRemoval(transactions: const [], removedTransactionIds: [feeId]),
    );

    TransactionMeta metaOf(String half) =>
        TransactionMetaStore.instance.get('${details.id}-$half');
    expect(storage.rows.keys, isNot(contains(feeId)));
    expect((metaOf('out').kind, metaOf('out').transferId), ('standard', null));

    // An answer from before the removal
    Transaction.fromJson(
      transactionJson('${details.id}-in', transferId: details.id, kind: 'funds_movement'),
    );
    expect((metaOf('in').kind, metaOf('in').transferId), ('standard', null));
  });

  test('without an answer everything is loaded again', () async {
    await publisher.publishUnanswered(accessToken: 't');

    expect(calls, ['show transactions', 'sync transactions']);
  });
}
