import 'package:uuid/uuid.dart';
import '../fork/server_rows.dart';
import '../models/offline_transaction.dart';
import '../models/transaction.dart';
import '../models/account.dart';
import 'database_helper.dart';
import 'log_service.dart';

class OfflineStorageService {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;
  final Uuid _uuid = const Uuid();
  final LogService _log = LogService.instance;

  // Transaction operations
  Future<OfflineTransaction> saveTransaction({
    required String accountId,
    required String name,
    required String date,
    required String amount,
    required String currency,
    required String nature,
    String? notes,
    String? categoryId,
    String? categoryName,
    String? merchantId,
    String? merchantName,
    List<String> tagIds = const [],
    List<String> tagNames = const [],
    String? serverId,
    SyncStatus syncStatus = SyncStatus.pending,
  }) async {
    // Generated once when the transaction enters the offline queue, then
    // persisted as transactions.local_id and reused as the mobile idempotency
    // key on every replay attempt.
    final localId = _uuid.v4();

    _log.info(
      'OfflineStorage',
      'saveTransaction called with syncStatus=$syncStatus',
    );

    final transaction = OfflineTransaction(
      id: serverId,
      localId: localId,
      accountId: accountId,
      name: name,
      date: date,
      amount: amount,
      currency: currency,
      nature: nature,
      notes: notes,
      categoryId: categoryId,
      categoryName: categoryName,
      merchantId: merchantId,
      merchantName: merchantName,
      tagIds: tagIds,
      tagNames: tagNames,
      syncStatus: syncStatus,
    );

    try {
      await _dbHelper.insertTransaction(transaction.toDatabaseMap());
      _log.info('OfflineStorage', 'Transaction saved successfully');
      return transaction;
    } catch (e) {
      _log.error(
        'OfflineStorage',
        'Failed to save transaction with ${e.runtimeType}',
      );
      rethrow;
    }
  }

  Future<List<OfflineTransaction>> getTransactions({String? accountId}) async {
    _log.debug(
      'OfflineStorage',
      'getTransactions called${accountId != null ? " with account filter" : ""}',
    );
    final transactionMaps =
        await _dbHelper.getTransactions(accountId: accountId);
    _log.debug('OfflineStorage',
        'Retrieved ${transactionMaps.length} transaction maps from database');

    final transactions = transactionMaps
        .map((map) => OfflineTransaction.fromDatabaseMap(map))
        .toList();
    _log.debug(
        'OfflineStorage', 'Returning ${transactions.length} transactions');
    return transactions;
  }

  /// fork: another number after every change to the cache. Null when unknown.
  Future<int?> changeCount() => _dbHelper.changeCount();

  Future<OfflineTransaction?> getTransactionByLocalId(String localId) async {
    final map = await _dbHelper.getTransactionByLocalId(localId);
    return map != null ? OfflineTransaction.fromDatabaseMap(map) : null;
  }

  Future<OfflineTransaction?> getTransactionByServerId(String serverId) async {
    final map = await _dbHelper.getTransactionByServerId(serverId);
    return map != null ? OfflineTransaction.fromDatabaseMap(map) : null;
  }

  Future<List<OfflineTransaction>> getPendingTransactions() async {
    final transactionMaps = await _dbHelper.getPendingTransactions();
    return transactionMaps
        .map((map) => OfflineTransaction.fromDatabaseMap(map))
        .toList();
  }

  Future<List<OfflineTransaction>> getPendingDeletes() async {
    final transactionMaps = await _dbHelper.getPendingDeletes();
    return transactionMaps
        .map((map) => OfflineTransaction.fromDatabaseMap(map))
        .toList();
  }

  Future<void> updateTransactionSyncStatus({
    required String localId,
    required SyncStatus syncStatus,
    String? serverId,
  }) async {
    final existing = await getTransactionByLocalId(localId);
    if (existing == null) return;

    final updated = existing.copyWith(
      syncStatus: syncStatus,
      id: serverId ?? existing.id,
      updatedAt: DateTime.now(),
    );

    await _dbHelper.updateTransaction(localId, updated.toDatabaseMap());
    // fork: a download can have brought it before the answer to the upload
    if (serverId != null) {
      await _dbHelper.deleteOtherCopies(serverId, keptLocalId: localId);
    }
  }

  Future<void> deleteTransaction(String localId) async {
    await _dbHelper.deleteTransaction(localId);
  }

  Future<void> deleteTransactionByServerId(String serverId) async {
    await _dbHelper.deleteTransactionByServerId(serverId);
  }

  Future<void> deleteTransactions(Iterable<String> localIds) =>
      _dbHelper.deleteTransactionsWhere('local_id', localIds);

  Future<void> deleteTransactionsByServerIds(Iterable<String> serverIds) =>
      _dbHelper.deleteTransactionsWhere('server_id', serverIds);

  /// Mark a transaction for pending deletion (offline delete)
  Future<void> markTransactionForDeletion(String serverId) async {
    _log.info('OfflineStorage', 'Marking transaction for pending deletion');

    // Find the transaction by server ID
    final existing = await getTransactionByServerId(serverId);
    if (existing == null) {
      _log.warning(
        'OfflineStorage',
        'Transaction not found, cannot mark for deletion',
      );
      return;
    }

    // Update its sync status to pendingDelete
    final updated = existing.copyWith(
      syncStatus: SyncStatus.pendingDelete,
      updatedAt: DateTime.now(),
    );

    await _dbHelper.updateTransaction(
        existing.localId, updated.toDatabaseMap());
    _log.info('OfflineStorage', 'Transaction marked as pending_delete');
  }

  /// Undo a pending transaction operation (either pending create or pending delete)
  Future<bool> undoPendingTransaction(
      String localId, SyncStatus currentStatus) async {
    _log.info(
      'OfflineStorage',
      'Undoing pending transaction with status $currentStatus',
    );

    final existing = await getTransactionByLocalId(localId);
    if (existing == null) {
      _log.warning('OfflineStorage', 'Transaction not found, cannot undo');
      return false;
    }

    if (currentStatus == SyncStatus.pending) {
      // For pending creates: delete the transaction completely
      _log.info('OfflineStorage', 'Deleting pending create transaction');
      await deleteTransaction(localId);
      return true;
    } else if (currentStatus == SyncStatus.pendingDelete) {
      // For pending deletes: restore to synced status
      _log.info(
        'OfflineStorage',
        'Restoring pending delete transaction to synced',
      );
      final updated = existing.copyWith(
        syncStatus: SyncStatus.synced,
        updatedAt: DateTime.now(),
      );
      await _dbHelper.updateTransaction(localId, updated.toDatabaseMap());
      return true;
    }

    _log.warning(
        'OfflineStorage', 'Cannot undo transaction with status $currentStatus');
    return false;
  }

  Future<void> upsertTransactionFromServer(
    Transaction transaction, {
    String? accountId,
  }) =>
      upsertTransactionsFromServer([transaction], accountId: accountId);

  // fork: few enough per database transaction that a read or a write of the
  // user gets its turn in between, and within SQLite's limit of variables
  static const _rowsPerWrite = 500;

  /// [accountId] stands in where the server names no account. Stops early once
  /// [isAbandoned].
  Future<void> upsertTransactionsFromServer(
    List<Transaction> serverTransactions, {
    String? accountId,
    bool Function()? isAbandoned,
  }) async {
    final withoutAccount =
        serverTransactions.where((t) => t.accountId.isEmpty).length;
    if (withoutAccount > 0) {
      _log.warning(
        'OfflineStorage',
        '$withoutAccount transactions have an empty accountId from server; fallbackGiven=${accountId != null}',
      );
    }

    for (var start = 0;
        start < serverTransactions.length;
        start += _rowsPerWrite) {
      if (isAbandoned?.call() ?? false) return;
      final chunk = serverTransactions.skip(start).take(_rowsPerWrite).toList();
      await _dbHelper.mergeTransactions(
        serverIds: chunk.map((t) => t.id).nonNulls.toSet(),
        merge: (cached) => rowsToWrite(
          chunk,
          cached: cached,
          accountId: accountId,
          newLocalId: _uuid.v4,
        ),
      );
    }
  }

  Future<void> clearTransactions() async {
    await _dbHelper.clearTransactions();
  }

  // Account operations (for caching)
  Future<void> saveAccount(Account account) async {
    final accountMap = {
      'id': account.id,
      'name': account.name,
      'balance': account.balance,
      'currency': account.currency,
      'classification': account.classification,
      'account_type': account.accountType,
      'synced_at': DateTime.now().toIso8601String(),
    };

    await _dbHelper.insertAccount(accountMap);
  }

  Future<void> saveAccounts(List<Account> accounts) async {
    final accountMaps = accounts
        .map((account) => {
              'id': account.id,
              'name': account.name,
              'balance': account.balance,
              'currency': account.currency,
              'classification': account.classification,
              'account_type': account.accountType,
              'synced_at': DateTime.now().toIso8601String(),
            })
        .toList();

    await _dbHelper.insertAccounts(accountMaps);
  }

  Future<List<Account>> getAccounts() async {
    final accountMaps = await _dbHelper.getAccounts();
    return accountMaps.map((map) => Account.fromJson(map)).toList();
  }

  Future<Account?> getAccountById(String id) async {
    final map = await _dbHelper.getAccountById(id);
    return map != null ? Account.fromJson(map) : null;
  }

  Future<void> clearAccounts() async {
    await _dbHelper.clearAccounts();
  }

  // Utility methods
  Future<void> clearAllData() async {
    await _dbHelper.clearAllData();
  }
}
