import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/server_rows.dart';
import 'package:sure_mobile/fork/transaction_cache_prune.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/services/offline_storage_service.dart';

import '../support/fake_sqflite.dart';

Transaction _fetched(String id, {String name = 'Shop', String accountId = 'checking'}) =>
    Transaction(
      id: id,
      accountId: accountId,
      name: name,
      date: '2026-11-15',
      amount: '€1.00',
      currency: 'EUR',
      nature: 'expense',
      categoryId: 'food',
    );

Map<String, dynamic> _cached(
  String localId, {
  String? serverId,
  String accountId = 'checking',
  SyncStatus status = SyncStatus.synced,
}) =>
    OfflineTransaction.fromTransaction(
      _fetched(serverId ?? '', accountId: accountId),
      localId: localId,
      syncStatus: status,
    ).toDatabaseMap()
      ..['server_id'] = serverId
      ..['updated_at'] = '2026-01-01T00:00:00.000';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('rowsToWrite', () {
    List<Map<String, dynamic>> write(
      List<Transaction> fetched, {
      List<Map<String, dynamic>> cached = const [],
      String? accountId,
    }) {
      var created = 0;
      return rowsToWrite(
        fetched,
        cached: cached,
        accountId: accountId,
        newLocalId: () => 'new-${++created}',
      );
    }

    test('leaves out what is already right', () {
      final cached = [_cached('one', serverId: 'a'), _cached('two', serverId: 'b')];
      final rows = write([_fetched('a'), _fetched('b', name: 'Changed')], cached: cached);

      expect(rows.single, containsPair('local_id', 'two'));
      expect(rows.single, containsPair('name', 'Changed'));
      expect(rows.single['created_at'], cached.last['created_at']);
      expect(rows.single['updated_at'], isNot(cached.last['updated_at']));
    });

    test('takes the state of the server for a deletion that failed', () {
      final cached = [_cached('one', serverId: 'a', status: SyncStatus.failed)];
      expect(write([_fetched('a')], cached: cached).single, containsPair('sync_status', 'synced'));
    });

    test('keeps the known account when the server names none', () {
      final fetched = [_fetched('a', accountId: '', name: 'Changed')];
      final cached = [_cached('one', serverId: 'a', accountId: 'savings')];

      expect(write(fetched, cached: cached).single['account_id'], 'savings');
      expect(write(fetched, cached: cached, accountId: 'asked').single['account_id'], 'asked');
      expect(write(fetched, accountId: 'asked').single['account_id'], 'asked');
      expect(write([_fetched('a')], accountId: 'asked').single['account_id'], 'checking');
    });

    test('writes a transaction that two pages contained once, as the later one had it', () {
      final rows = write([_fetched('a'), _fetched('a', name: 'Later')]);
      expect(rows.single, containsPair('name', 'Later'));
      expect(rows.single, containsPair('local_id', 'new-1'));
    });

    test('updates the first of two rows for the same transaction', () {
      final cached = [_cached('one', serverId: 'a'), _cached('two', serverId: 'a')];
      expect(write([_fetched('a', name: 'Changed')], cached: cached).single['local_id'], 'one');
    });

    test('ignores a transaction without an id', () {
      expect(write([Transaction.fromJson({'name': 'Shop'})]), isEmpty);
    });
  });

  group('the cache', () {
    final storage = OfflineStorageService();
    final fetched = [for (var i = 0; i < 1100; i++) _fetched('server-$i')];
    List<Object?> column(String name) =>
        [for (final row in FakeSqflite.instance.transactions) row[name]];

    setUp(FakeSqflite.install);

    test('takes over a thousand transactions in a few trips', () async {
      FakeSqflite.instance.transactions = [
        _cached('waiting', status: SyncStatus.pending),
        _cached('refused', status: SyncStatus.failed),
        _cached('known', serverId: 'server-7'),
      ];
      final waiting = FakeSqflite.instance.transactions.take(2).toList();

      await storage.upsertTransactionsFromServer(fetched);

      expect(FakeSqflite.instance.trips, 6);
      expect(FakeSqflite.instance.transactions.take(2), waiting);
      expect(column('server_id').nonNulls.toSet(), {for (final t in fetched) t.id});
      expect(column('local_id'), hasLength(1102));

      FakeSqflite.instance.trips = 0;
      await storage.upsertTransactionsFromServer(fetched);
      expect(FakeSqflite.instance.trips, 3, reason: 'It only reads when nothing changed');
    });

    test('stops between two writes', () async {
      var isOver = false;
      await storage.upsertTransactionsFromServer(fetched, isAbandoned: () {
        final wasOver = isOver;
        isOver = true;
        return wasOver;
      });
      expect(column('server_id'), hasLength(500));
    });

    test('drops many outdated rows in one trip', () async {
      await storage.upsertTransactionsFromServer(fetched);
      FakeSqflite.instance.trips = 0;

      await pruneStaleTransactions(
        storage,
        ServerTransactionSnapshot(fetched: [fetched.first], reportedTotalCount: 1),
      );
      expect(column('server_id'), ['server-0']);
      expect(FakeSqflite.instance.trips, 2);
    });
  });
}
