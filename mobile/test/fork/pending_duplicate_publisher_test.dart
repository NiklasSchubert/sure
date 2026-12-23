import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/pending_duplicate_publisher.dart';
import 'package:sure_mobile/fork/transaction_cache_prune.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/services/offline_storage_service.dart';

import '../support/category_fakes.dart';

class _FakeStorage implements OfflineStorageService {
  final Map<String, Transaction> rows;
  bool isBroken = false;
  void Function()? beforeDelete;

  _FakeStorage(List<Transaction> initial) : rows = {for (final row in initial) row.id!: row};

  @override
  Future<List<OfflineTransaction>> getTransactions({String? accountId}) async => [
        for (final row in rows.values) OfflineTransaction.fromTransaction(row, localId: row.id!),
      ];

  @override
  Future<void> deleteTransactions(Iterable<String> localIds) async =>
      localIds.toList().forEach(rows.remove);

  @override
  Future<void> deleteTransactionByServerId(String serverId) async {
    beforeDelete?.call();
    if (isBroken) throw StateError('broken');
    rows.remove(serverId);
  }

  @override
  Future<void> upsertTransactionFromServer(Transaction transaction, {String? accountId}) async =>
      rows[transaction.id!] = transaction;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Transaction transaction(String id, {String date = '2026-11-15'}) => Transaction(
        id: id,
        accountId: 'checking',
        name: 'Shop $id',
        date: date,
        amount: '€10.00',
        currency: 'EUR',
        nature: 'expense',
      );

  late List<String> calls;
  late _FakeStorage storage;
  late PendingDuplicatePublisher publisher;

  setUp(() {
    calls = [];
    storage = _FakeStorage([transaction('hold'), transaction('booked')]);
    publisher = PendingDuplicatePublisher(
      transactionsProvider: FakeTransactionsProvider(calls),
      storage: storage,
    );
  });

  /// What a sync does at its end, after writing [fetched] to the cache.
  Future<void> finishSync(List<Transaction> fetched, {int? totalCount}) async {
    for (final row in fetched) {
      await storage.upsertTransactionFromServer(row);
    }
    await pruneStaleTransactions(
      storage,
      ServerTransactionSnapshot(fetched: fetched, reportedTotalCount: totalCount),
    );
  }

  test('the cache is right before the server is asked again, and budgets reload', () async {
    final revisionBefore = categoryRevision.value;

    await publisher.publishRemoval(
      accessToken: 't',
      removedId: 'hold',
      booked: transaction('booked', date: '2026-11-12'),
    );

    expect(storage.rows.keys, ['booked']);
    expect(storage.rows['booked']?.date, '2026-11-12');
    expect(calls, ['reload transactions', 'sync transactions']);
    expect(categoryRevision.value, revisionBefore + 1);
  });

  test('without an answer only the removed transaction goes', () async {
    await publisher.publishRemoval(accessToken: 't', removedId: 'hold');

    expect(storage.rows.keys, ['booked']);
    expect(calls, contains('sync transactions'));
  });

  test('a broken cache does not stop the rest', () async {
    storage.isBroken = true;
    await publisher.publishRemoval(accessToken: 't', removedId: 'hold');

    expect(calls, ['reload transactions', 'sync transactions']);
  });

  test('a sync that started before the merge does not bring the old state back', () async {
    await publisher.publishRemoval(
      accessToken: 't',
      removedId: 'hold',
      booked: transaction('booked', date: '2026-11-12'),
    );

    await finishSync([transaction('hold'), transaction('booked')], totalCount: 2);
    expect(storage.rows.keys, ['booked']);
    expect(storage.rows['booked']?.date, '2026-11-12');

    // Even when its pages prove nothing about other rows
    await finishSync([transaction('hold')]);
    expect(storage.rows.keys, ['booked']);
  });

  test('an edit of the booking since the merge survives an older sync', () async {
    final editCountAtStart = rememberedEditCount;
    await publisher.publishRemoval(
      accessToken: 't',
      removedId: 'hold',
      booked: transaction('booked', date: '2026-11-12'),
    );
    rememberEdit(transaction('booked', date: '2026-11-01'));

    final fetched = [transaction('hold'), transaction('booked')];
    for (final row in fetched) {
      await storage.upsertTransactionFromServer(row);
    }
    await pruneStaleTransactions(
      storage,
      ServerTransactionSnapshot(
        fetched: fetched,
        reportedTotalCount: 2,
        editCountAtStart: editCountAtStart,
      ),
    );

    expect(storage.rows.keys, ['booked']);
    expect(storage.rows['booked']?.date, '2026-11-01');
  });

  test('the survivor replaces an edit from before the merge in a sync older than both', () async {
    final editCountAtStart = rememberedEditCount;
    rememberEdit(transaction('booked', date: '2026-11-01'));
    await publisher.publishRemoval(
      accessToken: 't',
      removedId: 'hold',
      booked: transaction('booked', date: '2026-11-12'),
    );

    // Its page with the booking was loaded after the merge
    await pruneStaleTransactions(
      storage,
      ServerTransactionSnapshot(
        fetched: [transaction('booked')],
        reportedTotalCount: null,
        editCountAtStart: editCountAtStart,
      ),
    );

    expect(storage.rows['booked']?.date, '2026-11-12');
  });

  test('another merge during the end of a sync does not break it', () async {
    await publisher.publishRemoval(accessToken: 't', removedId: 'hold');
    storage.beforeDelete = () => rememberMerge(removedId: 'other-hold', survivor: null);

    await finishSync([transaction('hold'), transaction('booked')], totalCount: 2);

    expect(storage.rows.keys, ['booked']);
  });

  test('a later sync keeps what the server says about the booking', () async {
    await publisher.publishRemoval(
      accessToken: 't',
      removedId: 'hold',
      booked: transaction('booked', date: '2026-11-12'),
    );

    await finishSync([transaction('booked', date: '2026-11-20')], totalCount: 1);

    expect(storage.rows['booked']?.date, '2026-11-20');
  });
}
