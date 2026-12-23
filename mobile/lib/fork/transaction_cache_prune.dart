import '../models/offline_transaction.dart';
import '../models/transaction.dart';
import '../services/offline_storage_service.dart';

/// What one paginated `GET /api/v1/transactions` run returned.
class ServerTransactionSnapshot {
  ServerTransactionSnapshot({
    required Iterable<Transaction> fetched,
    required this.reportedTotalCount,
    this.accountId,
  }) : serverIds = {
          for (final transaction in fetched)
            if (transaction.id != null) transaction.id!,
        };

  final Set<String> serverIds;

  /// `pagination.total_count` of the last page; null when the server sent no
  /// pagination, so completeness cannot be proven.
  final int? reportedTotalCount;

  /// The account the fetch was scoped to; null for all accounts.
  final String? accountId;

  /// Rows shifting between pages while paginating show up as duplicate ids,
  /// so distinct ids must match the total, not the fetched row count.
  bool get complete => serverIds.length == reportedTotalCount;
}

/// Per transaction a merge on this device deleted, the one that took its
/// place, null when the answer got lost.
final _survivorsByRemovedId = <String, Transaction?>{};

void rememberMerge({required String removedId, required Transaction? survivor}) {
  _survivorsByRemovedId[removedId] = survivor;
}

// An answer that still has the deleted transaction is older than the merge, so
// it wrote the old survivor to the cache as well
Future<void> _restoreMerges(
  OfflineStorageService storage,
  ServerTransactionSnapshot snapshot,
) async {
  // Another merge can be remembered while this waits for the storage
  final merges = [..._survivorsByRemovedId.entries];
  for (final MapEntry(key: removedId, value: survivor) in merges) {
    if (!snapshot.serverIds.contains(removedId)) continue;
    await storage.deleteTransactionByServerId(removedId);
    if (survivor != null) await storage.upsertTransactionFromServer(survivor);
  }
}

/// Local ids of synced rows the server no longer returns. Unsynced local
/// changes are never stale, and an incomplete fetch proves nothing.
Set<String> staleTransactionLocalIds(
  Iterable<OfflineTransaction> cached,
  ServerTransactionSnapshot snapshot,
) {
  if (!snapshot.complete) return const {};

  return {
    for (final transaction in cached)
      if (transaction.syncStatus == SyncStatus.synced &&
          transaction.id != null &&
          _inScope(transaction, snapshot.accountId) &&
          !snapshot.serverIds.contains(transaction.id))
        transaction.localId,
  };
}

bool _inScope(OfflineTransaction transaction, String? accountId) {
  return accountId == null || transaction.accountId == accountId;
}

Future<int> pruneStaleTransactions(
  OfflineStorageService storage,
  ServerTransactionSnapshot snapshot,
) async {
  await _restoreMerges(storage, snapshot);
  if (!snapshot.complete) return 0;

  final cached = await storage.getTransactions(accountId: snapshot.accountId);
  final staleLocalIds = staleTransactionLocalIds(cached, snapshot);
  for (final localId in staleLocalIds) {
    await storage.deleteTransaction(localId);
  }
  return staleLocalIds.length;
}
