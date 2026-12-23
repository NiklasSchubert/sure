import 'package:flutter/foundation.dart';

import '../models/category.dart' as models;
import '../models/offline_transaction.dart';
import '../models/transaction.dart';
import '../services/database_helper.dart';
import '../services/log_service.dart';
import '../services/offline_storage_service.dart';
import 'transaction_meta_store.dart';

/// What one paginated `GET /api/v1/transactions` run returned.
class ServerTransactionSnapshot {
  ServerTransactionSnapshot({
    required Iterable<Transaction> fetched,
    required this.reportedTotalCount,
    this.accountId,
    this.editCountAtStart,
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

  /// [rememberedEditCount] when the fetch began.
  final int? editCountAtStart;

  /// Rows shifting between pages while paginating show up as duplicate ids,
  /// so distinct ids must match the total, not the fetched row count.
  bool get complete => serverIds.length == reportedTotalCount;
}

typedef _AssignedCategory = ({models.Category? category});

/// The last change to a transaction on this device: what the server answered
/// to an edit, a category given to it since, or both.
typedef _LocalChange = ({int number, Transaction? saved, _AssignedCategory? assigned});

final _changesById = <String, _LocalChange>{};
int _changeCount = 0;

/// Per transaction a merge on this device deleted, the id of the one that took
/// its place, null when the answer got lost.
final _survivorIdsByRemovedId = <String, String?>{};

/// Grows with every change, so that a sync can tell which it may have missed.
int get rememberedEditCount => _changeCount;

void rememberEdit(Transaction saved) {
  final id = saved.id;
  if (id == null) return;
  _changesById[id] = (number: ++_changeCount, saved: saved, assigned: null);
}

void rememberMerge({required String removedId, required Transaction? survivor}) {
  if (survivor != null) rememberEdit(survivor);
  _survivorIdsByRemovedId[removedId] = survivor?.id;
}

/// Whether the transaction was deleted or merged away on this device.
bool wasRemovedHere(String? id) => _survivorIdsByRemovedId.containsKey(id);

/// Puts back the flags that a sync, also one that failed halfway, read before
/// a change made here since [editCountAtStart].
void restoreOverwrittenFlags({required int editCountAtStart}) {
  for (final change in _changesById.values) {
    final saved = change.saved;
    final id = saved?.id;
    if (saved == null || id == null || change.number <= editCountAtStart) continue;
    TransactionMetaStore.instance.restoreReporting(id, kind: saved.kind, excluded: saved.excluded);
  }
}

/// Remembers the category the server has just given to the transactions with
/// these ids, or taken from them when it is null, and writes it to the cache.
/// Never throws.
Future<void> cacheAssignedCategory(
  Iterable<String> transactionIds,
  models.Category? category, {
  DatabaseHelper? database,
}) async {
  final ids = transactionIds.toList();
  for (final id in ids) {
    _changesById[id] = (
      number: ++_changeCount,
      saved: _changesById[id]?.saved,
      assigned: (category: category),
    );
  }
  for (final id in ids) {
    await _writeAssignedCategory(id, database);
  }
}

// Reads the category last, as another change can replace it meanwhile
Future<void> _writeAssignedCategory(String id, DatabaseHelper? database) async {
  final helper = database ?? DatabaseHelper.instance;
  try {
    final row = await helper.getTransactionByServerId(id);
    final assigned = _changesById[id]?.assigned;
    if (row == null || assigned == null) return;

    final newCategory = {
      'category_id': assigned.category?.id,
      'category_name': assigned.category?.name,
    };
    // SQLite leaves the other columns alone, the store on the web does not
    await helper.updateTransaction(
      row['local_id'] as String,
      kIsWeb ? {...row, ...newCategory} : newCategory,
    );
  } catch (e) {
    LogService.instance.warning(
      'TransactionCache',
      'Could not update a cached category: ${e.runtimeType}',
    );
  }
}

Future<void> _restoreChange(
  String id,
  OfflineStorageService storage,
  DatabaseHelper? database,
) async {
  final saved = _changesById[id]?.saved;
  if (saved != null) await storage.upsertTransactionFromServer(saved);
  if (_changesById[id]?.assigned != null) await _writeAssignedCategory(id, database);
}

Future<void> _restoreChanges(
  OfflineStorageService storage,
  ServerTransactionSnapshot snapshot,
  DatabaseHelper? database,
) async {
  // Another change can be remembered while this waits for the storage
  final ids = [..._changesById.keys];
  for (final id in ids) {
    final mayBeOutdated = snapshot.serverIds.contains(id) && _changedSince(snapshot, id);
    if (mayBeOutdated) await _restoreChange(id, storage, database);
  }
}

// An answer that still has the deleted transaction is older than the merge, so
// it wrote the old survivor to the cache as well
Future<void> _restoreMerges(
  OfflineStorageService storage,
  ServerTransactionSnapshot snapshot,
  DatabaseHelper? database,
) async {
  final merges = [..._survivorIdsByRemovedId.entries];
  for (final MapEntry(key: removedId, value: survivorId) in merges) {
    if (!snapshot.serverIds.contains(removedId)) continue;
    await storage.deleteTransactionByServerId(removedId);
    if (survivorId != null) await _restoreChange(survivorId, storage, database);
  }
}

/// Whether the fetch may be older than a change here, so that it can lack a
/// transaction created meanwhile.
bool _changedSince(ServerTransactionSnapshot snapshot, String? id) {
  final change = _changesById[id];
  final editCountAtStart = snapshot.editCountAtStart;
  return change != null && editCountAtStart != null && change.number > editCountAtStart;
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
  ServerTransactionSnapshot snapshot, {
  DatabaseHelper? database,
}) async {
  await _restoreChanges(storage, snapshot, database);
  await _restoreMerges(storage, snapshot, database);
  if (!snapshot.complete) return 0;

  final cached = await storage.getTransactions(accountId: snapshot.accountId);
  final staleLocalIds = staleTransactionLocalIds(
    cached.where((transaction) => !_changedSince(snapshot, transaction.id)),
    snapshot,
  );
  for (final localId in staleLocalIds) {
    await storage.deleteTransaction(localId);
  }
  return staleLocalIds.length;
}
