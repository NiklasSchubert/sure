import 'dart:async';

import '../models/transaction.dart';
import '../providers/transactions_provider.dart';
import '../services/log_service.dart';
import '../services/offline_storage_service.dart';
import 'category_change_publisher.dart';
import 'transaction_cache_prune.dart';

/// Brings the rest of the app up to date once a pending transaction was merged.
class PendingDuplicatePublisher {
  final TransactionsProvider _transactionsProvider;
  final OfflineStorageService _storage;

  PendingDuplicatePublisher({
    required TransactionsProvider transactionsProvider,
    OfflineStorageService? storage,
  })  : _transactionsProvider = transactionsProvider,
        _storage = storage ?? OfflineStorageService();

  /// [booked] is what the merge answered with, null when that got lost. Never
  /// throws: the merge itself is done.
  Future<void> publishRemoval({
    required String accessToken,
    required String removedId,
    Transaction? booked,
  }) async {
    rememberMerge(removedId: removedId, survivor: booked);
    try {
      await _storage.deleteTransactionByServerId(removedId);
      if (booked != null) await _storage.upsertTransactionFromServer(booked);
    } catch (e) {
      LogService.instance.warning(
        'PendingDuplicatePublisher',
        'Could not update cached transactions: ${e.runtimeType}',
      );
    }
    // The booking can have moved to another month or category
    categoryRevision.value++;

    await showCached(accessToken: accessToken);
    syncInBackground(accessToken: accessToken);
  }

  Future<void> showCached({required String accessToken}) =>
      _transactionsProvider.fetchTransactions(accessToken: accessToken);

  void syncInBackground({required String accessToken}) {
    unawaited(_transactionsProvider.fetchTransactions(accessToken: accessToken, forceSync: true));
  }
}
