import '../models/offline_transaction.dart';
import '../models/transaction.dart';

/// The rows to write so that the cache has [fetched], with the [cached] rows of
/// the same server ids. A row that is already right is left out.
List<Map<String, dynamic>> rowsToWrite(
  Iterable<Transaction> fetched, {
  required Iterable<Map<String, dynamic>> cached,
  required String? accountId,
  required String Function() newLocalId,
}) {
  final rowsByServerId = <Object?, Map<String, dynamic>>{};
  for (final row in cached) {
    rowsByServerId.putIfAbsent(row['server_id'], () => row);
  }

  final written = <Object?, Map<String, dynamic>>{};
  for (final transaction in fetched) {
    final serverId = transaction.id;
    if (serverId == null) continue;

    final row = rowsByServerId[serverId];
    final merged = _merged(
      transaction,
      row: row,
      accountId: transaction.accountId.isEmpty ? accountId ?? '' : transaction.accountId,
      newLocalId: newLocalId,
    ).toDatabaseMap();
    if (row != null && _isSame(row, merged)) continue;

    rowsByServerId[serverId] = merged;
    written[merged['local_id']] = merged;
  }
  return [...written.values];
}

OfflineTransaction _merged(
  Transaction transaction, {
  required Map<String, dynamic>? row,
  required String accountId,
  required String Function() newLocalId,
}) {
  if (row == null) {
    return OfflineTransaction.fromTransaction(transaction, localId: newLocalId())
        .copyWith(accountId: accountId);
  }
  final cached = OfflineTransaction.fromDatabaseMap(row);
  return cached.mergeServerTransaction(
    transaction,
    accountId: accountId.isEmpty ? cached.accountId : accountId,
  );
}

bool _isSame(Map<String, dynamic> row, Map<String, dynamic> merged) =>
    merged.entries.every((column) => column.key == 'updated_at' || row[column.key] == column.value);
