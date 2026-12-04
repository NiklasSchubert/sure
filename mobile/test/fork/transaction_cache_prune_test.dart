import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/transaction_cache_prune.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/models/transaction.dart';

void main() {
  OfflineTransaction cached(
    String localId, {
    String? serverId,
    String accountId = 'checking',
    SyncStatus syncStatus = SyncStatus.synced,
  }) {
    return OfflineTransaction(
      id: serverId,
      localId: localId,
      accountId: accountId,
      name: 'Shop',
      date: '2026-11-15',
      amount: '€1.00',
      currency: 'EUR',
      nature: 'expense',
      syncStatus: syncStatus,
    );
  }

  Transaction server(String id, {String accountId = 'checking'}) {
    return Transaction(
      id: id,
      accountId: accountId,
      name: 'Shop',
      date: '2026-11-15',
      amount: '€1.00',
      currency: 'EUR',
      nature: 'expense',
    );
  }

  final kept = cached('local-kept', serverId: 'kept');
  final deletedOnServer = cached('local-gone', serverId: 'gone');
  final otherAccountGone =
      cached('local-savings', serverId: 'savings-gone', accountId: 'savings');

  test('a complete full sync drops synced rows the server no longer has', () {
    final snapshot = ServerTransactionSnapshot(
      fetched: [server('kept')],
      reportedTotalCount: 1,
    );

    final stale = staleTransactionLocalIds(
      [kept, deletedOnServer, otherAccountGone],
      snapshot,
    );

    expect(stale, {'local-gone', 'local-savings'});
  });

  test('an account-scoped sync only prunes inside that account', () {
    final snapshot = ServerTransactionSnapshot(
      fetched: [server('kept')],
      reportedTotalCount: 1,
      accountId: 'checking',
    );

    final stale = staleTransactionLocalIds(
      [kept, deletedOnServer, otherAccountGone],
      snapshot,
    );

    expect(stale, {'local-gone'});
  });

  test('unsynced local changes survive', () {
    final snapshot = ServerTransactionSnapshot(
      fetched: const [],
      reportedTotalCount: 0,
    );
    final unsynced = [
      cached('local-new'),
      cached('local-pending', serverId: 'p', syncStatus: SyncStatus.pending),
      cached('local-failed', serverId: 'f', syncStatus: SyncStatus.failed),
      cached('local-delete',
          serverId: 'd', syncStatus: SyncStatus.pendingDelete),
    ];

    expect(staleTransactionLocalIds(unsynced, snapshot), isEmpty);
  });

  test('a fetch that stopped partway prunes nothing', () {
    final snapshot = ServerTransactionSnapshot(
      fetched: [server('kept')],
      reportedTotalCount: 250,
    );

    expect(snapshot.complete, isFalse);
    expect(
        staleTransactionLocalIds([kept, deletedOnServer], snapshot), isEmpty);
  });

  test('a response without pagination prunes nothing', () {
    final snapshot = ServerTransactionSnapshot(
      fetched: [server('kept')],
      reportedTotalCount: null,
    );

    expect(snapshot.complete, isFalse);
    expect(
        staleTransactionLocalIds([kept, deletedOnServer], snapshot), isEmpty);
  });

  test('rows repeated across shifting pages do not count as complete', () {
    final snapshot = ServerTransactionSnapshot(
      fetched: [server('kept'), server('kept')],
      reportedTotalCount: 2,
    );

    expect(snapshot.complete, isFalse);
    expect(
        staleTransactionLocalIds([kept, deletedOnServer], snapshot), isEmpty);
  });
}
