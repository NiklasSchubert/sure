import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models/transaction.dart';
import '../providers/transactions_provider.dart';
import '../services/log_service.dart';
import '../services/offline_storage_service.dart';
import 'category_change_publisher.dart';
import 'session.dart';
import 'transaction_cache_prune.dart';
import 'transaction_meta_store.dart';
import 'transfer_service.dart';

/// Brings the transactions and budgets up to date after a transfer was
/// created, changed or removed, also once the screen that did it is gone. The
/// balances are followed by AccountRecalculations. Never throws: the write
/// itself is done.
class TransferPublisher {
  final TransactionsProvider _transactions;
  final OfflineStorageService _storage;
  final Session _session = Session.current;

  TransferPublisher({
    required TransactionsProvider transactions,
    OfflineStorageService? storage,
  })  : _transactions = transactions,
        _storage = storage ?? OfflineStorageService();

  factory TransferPublisher.of(BuildContext context) =>
      TransferPublisher(transactions: context.read<TransactionsProvider>());

  /// Completes once the lists show [details].
  Future<void> publish({required String accessToken, required TransferDetails details}) =>
      _publish(accessToken: accessToken, changed: details.transactions);

  /// [removal] is null when the answer got lost.
  Future<void> publishRemoval({
    required String accessToken,
    required String transferId,
    TransferRemoval? removal,
  }) async {
    if (_session.isOver) return;
    TransactionMetaStore.instance.endTransfer(transferId);
    await _publish(
      accessToken: accessToken,
      changed: removal?.transactions ?? const [],
      removedIds: removal?.removedTransactionIds ?? const [],
    );
  }

  /// The automatic matches with [endedIds] are no transfers any more.
  Future<void> publishReview({
    required String accessToken,
    Iterable<String> endedIds = const [],
  }) async {
    if (_session.isOver) return;
    endedIds.forEach(TransactionMetaStore.instance.endTransfer);
    await _publish(accessToken: accessToken, changed: const []);
  }

  /// Loads everything again after a write whose answer got lost.
  Future<void> publishUnanswered({required String accessToken}) =>
      _publish(accessToken: accessToken, changed: const []);

  Future<void> _publish({
    required String accessToken,
    required List<Transaction> changed,
    List<String> removedIds = const [],
  }) async {
    if (_session.isOver) return;
    // A sync that started before the write lacks them, or has their old state
    changed.forEach(rememberEdit);
    for (final id in removedIds) {
      rememberMerge(removedId: id, survivor: null);
    }
    await _updateCache(changed, removedIds);
    if (_session.isOver) return;
    categoryRevision.value++;
    await _transactions.fetchTransactions(accessToken: accessToken);
    if (_session.isOver) return;

    unawaited(_transactions.fetchTransactions(accessToken: accessToken, forceSync: true));
  }

  Future<void> _updateCache(List<Transaction> changed, List<String> removedIds) async {
    try {
      for (final id in removedIds) {
        await _storage.deleteTransactionByServerId(id);
      }
      for (final transaction in changed) {
        if (_session.isOver) return;
        await _storage.upsertTransactionFromServer(transaction);
      }
    } catch (e) {
      LogService.instance.warning(
        'TransferPublisher',
        'Could not update cached transactions: ${e.runtimeType}',
      );
    }
  }
}
