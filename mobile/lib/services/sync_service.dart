import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../fork/downloaded_accounts.dart';
import '../fork/pending_uploads.dart';
import '../fork/session.dart';
import '../fork/sync_queue.dart';
import '../fork/transaction_cache_prune.dart';
import '../models/offline_transaction.dart';
import '../models/transaction.dart';
import 'offline_storage_service.dart';
import 'transactions_service.dart';
import 'accounts_service.dart';
import 'connectivity_service.dart';
import 'log_service.dart';
import 'telemetry_service.dart';

class SyncService with ChangeNotifier {
  final OfflineStorageService _offlineStorage = OfflineStorageService();
  final TransactionsService _transactionsService = TransactionsService();
  final AccountsService _accountsService = AccountsService();
  final LogService _log = LogService.instance;

  // fork: every sync goes through it
  late final SyncQueue _queue = SyncQueue(run: _run, onChanged: notifyListeners);
  String? _syncError;
  DateTime? _lastSyncTime;

  bool get isSyncing => _queue.isBusy;
  SyncOutcome? get lastOutcome => _queue.lastOutcome;
  String? get syncError => _syncError;
  DateTime? get lastSyncTime => _lastSyncTime;

  // fork: nothing may go on for a user who has signed out meanwhile
  static SyncResult _signedOut() => SyncResult(success: false);

  /// Sync pending deletes to server (internal method without sync lock check)
  Future<SyncResult> _syncPendingDeletesInternal(String accessToken) async {
    final session = Session.current; // fork
    int successCount = 0;
    int failureCount = 0;
    String? lastError;

    try {
      final pendingDeletes = await _offlineStorage.getPendingDeletes();
      _log.info('SyncService',
          'Found ${pendingDeletes.length} pending deletes to process');
      TelemetryService.instance.addBreadcrumb(
        'sync',
        'pending_delete_replay_started',
        data: {'count': pendingDeletes.length},
      );

      if (pendingDeletes.isEmpty) {
        TelemetryService.instance.addBreadcrumb(
          'sync',
          'pending_delete_replay_finished',
          data: {
            'success_count': 0,
            'failure_count': 0,
          },
        );
        return SyncResult(success: true, syncedCount: 0);
      }

      for (final transaction in pendingDeletes) {
        if (session.isOver) return _signedOut();
        try {
          // fork: undone while this was waiting for its turn
          final current = await _offlineStorage
              .getTransactionByLocalId(transaction.localId);
          if (current?.syncStatus != SyncStatus.pendingDelete) continue;

          // Only attempt to delete on server if the transaction has a server ID
          if (transaction.id != null && transaction.id!.isNotEmpty) {
            _log.info(
                'SyncService', 'Deleting pending transaction from server');
            final result = await _transactionsService.deleteTransaction(
              accessToken: accessToken,
              transactionId: transaction.id!,
            );

            if (isUndecided(result)) {
              return SyncResult(
                success: false,
                isUndecided: true,
                syncedCount: successCount,
                failedCount: failureCount,
                error: result['error'] as String?,
              );
            }

            // fork: an earlier answer can have got lost
            final isAlreadyGone = result['status_code'] == 404;
            if (result['success'] == true || isAlreadyGone) {
              _log.info(
                  'SyncService', 'Delete success! Removing from local storage');
              // Delete from local storage completely
              await _offlineStorage.deleteTransaction(transaction.localId);
              successCount++;
            } else {
              // Mark as failed but keep it as pending delete for retry
              _log.error('SyncService', 'Delete failed: ${result['error']}');
              await _offlineStorage.updateTransactionSyncStatus(
                localId: transaction.localId,
                syncStatus: SyncStatus.failed,
              );
              failureCount++;
              lastError = result['error'] as String?;
            }
          } else {
            // No server ID means it was never synced to server, just delete locally
            _log.info(
              'SyncService',
              'Pending delete has no server ID, deleting locally only',
            );
            await _offlineStorage.deleteTransaction(transaction.localId);
            successCount++;
          }
        } catch (e) {
          // Mark as failed
          _log.error(
            'SyncService',
            'Delete failed with ${e.runtimeType}',
          );
          await _offlineStorage.updateTransactionSyncStatus(
            localId: transaction.localId,
            syncStatus: SyncStatus.failed,
          );
          failureCount++;
          lastError = e.toString();
        }
      }

      _log.info('SyncService',
          'Delete complete: $successCount success, $failureCount failed');
      TelemetryService.instance.addBreadcrumb(
        'sync',
        'pending_delete_replay_finished',
        data: {
          'success_count': successCount,
          'failure_count': failureCount,
        },
      );

      return SyncResult(
        success: failureCount == 0,
        syncedCount: successCount,
        failedCount: failureCount,
        error: failureCount > 0 ? lastError : null,
      );
    } catch (e) {
      _log.error(
        'SyncService',
        'Sync pending deletes failed with ${e.runtimeType}',
      );
      return SyncResult(
        success: false,
        syncedCount: successCount,
        failedCount: failureCount,
        error: e.toString(),
      );
    }
  }

  /// Sync pending transactions to server (internal method without sync lock check)
  Future<SyncResult> _syncPendingTransactionsInternal(
      String accessToken) async {
    final session = Session.current; // fork
    int successCount = 0;
    int failureCount = 0;
    String? lastError;

    try {
      final pendingTransactions =
          await _offlineStorage.getPendingTransactions();
      _log.info('SyncService',
          'Found ${pendingTransactions.length} pending transactions to upload');
      TelemetryService.instance.addBreadcrumb(
        'sync',
        'pending_upload_replay_started',
        data: {'count': pendingTransactions.length},
      );

      if (pendingTransactions.isEmpty) {
        TelemetryService.instance.addBreadcrumb(
          'sync',
          'pending_upload_replay_finished',
          data: {
            'success_count': 0,
            'failure_count': 0,
          },
        );
        return SyncResult(success: true, syncedCount: 0);
      }

      for (final transaction in pendingTransactions) {
        if (session.isOver) return _signedOut();
        try {
          _log.info('SyncService', 'Uploading pending transaction');
          final answer = await PendingUploads.instance.upload(
            transaction.localId,
            accessToken: accessToken,
            service: _transactionsService,
            storage: _offlineStorage,
          );
          if (session.isOver) return _signedOut();

          switch (answer.state) {
            case UploadState.sent:
              successCount++;
            case UploadState.refused:
              _log.error('SyncService', 'Upload failed: ${answer.error}');
              failureCount++;
              lastError = answer.error;
            case UploadState.undecided:
              return SyncResult(
                success: false,
                isUndecided: true,
                syncedCount: successCount,
                failedCount: failureCount,
                error: answer.error,
              );
            case UploadState.notWaiting:
              break;
          }
        } catch (e) {
          // Mark as failed
          _log.error(
            'SyncService',
            'Upload failed with ${e.runtimeType}',
          );
          await _offlineStorage.updateTransactionSyncStatus(
            localId: transaction.localId,
            syncStatus: SyncStatus.failed,
          );
          failureCount++;
          lastError = e.toString();
        }
      }

      _log.info('SyncService',
          'Upload complete: $successCount success, $failureCount failed');
      TelemetryService.instance.addBreadcrumb(
        'sync',
        'pending_upload_replay_finished',
        data: {
          'success_count': successCount,
          'failure_count': failureCount,
        },
      );

      return SyncResult(
        success: failureCount == 0,
        syncedCount: successCount,
        failedCount: failureCount,
        error: failureCount > 0 ? lastError : null,
      );
    } catch (e) {
      _log.error(
        'SyncService',
        'Sync pending transactions failed with ${e.runtimeType}',
      );
      return SyncResult(
        success: false,
        syncedCount: successCount,
        failedCount: failureCount,
        error: e.toString(),
      );
    }
  }

  /// Sync pending transactions to server
  Future<SyncResult> syncPendingTransactions(String accessToken) async =>
      (await _queue.add(SyncRequest.uploads(accessToken))).ofUploads;

  /// Download transactions from server and update local cache, once everything
  /// pending is uploaded
  Future<SyncResult> syncFromServer({
    required String accessToken,
    String? accountId,
  }) async {
    final request = SyncRequest.transactions(accessToken, accountId: accountId);
    return (await _queue.add(request)).ofTransactions;
  }

  Future<SyncResult> _downloadTransactions({
    required String accessToken,
    String? accountId,
  }) async {
    final session = Session.current; // fork
    final editCountAtStart = rememberedEditCount;
    final telemetrySpan = TelemetryService.instance.startSpan(
      'sync.transactions_fetch',
      'Mobile transaction fetch',
      data: {'scoped_account': accountId != null},
    );
    var telemetrySpanFinished = false;
    var telemetrySucceeded = false;
    Object? telemetryThrowable;

    Future<void> finishTelemetrySpan({
      required bool success,
      Object? throwable,
    }) async {
      if (telemetrySpanFinished) return;

      telemetrySpanFinished = true;
      await TelemetryService.instance.finishSpan(
        telemetrySpan,
        success: success,
        throwable: throwable,
      );
    }

    try {
      _log.info('SyncService', '========== SYNC FROM SERVER START ==========');
      _log.info(
        'SyncService',
        accountId == null
            ? 'Fetching transactions for all accounts'
            : 'Fetching transactions for scoped account',
      );
      TelemetryService.instance.addBreadcrumb(
        'sync',
        'transactions_fetch_started',
        data: {'scoped_account': accountId != null},
      );

      List<Transaction> allTransactions = [];
      int currentPage = 1;
      int totalPages = 1;
      int? reportedTotalCount;
      const int perPage = 100; // Use maximum allowed by backend

      // Fetch all pages
      while (currentPage <= totalPages) {
        _log.info('SyncService',
            '>>> Fetching page $currentPage of $totalPages (perPage: $perPage)');
        TelemetryService.instance.addBreadcrumb(
          'sync',
          'transactions_fetch_page',
          data: {
            'page': currentPage,
            'total_pages': totalPages,
            'per_page': perPage,
          },
        );

        final result = await _transactionsService.getTransactions(
          accessToken: accessToken,
          accountId: accountId,
          page: currentPage,
          perPage: perPage,
        );
        if (session.isOver) {
          forgetTransactions(result['transactions']);
          return _signedOut();
        }

        _log.debug('SyncService',
            'API call completed for page $currentPage, success: ${result['success']}');

        if (result['success'] == true) {
          final pageTransactions =
              (result['transactions'] as List<dynamic>?)?.cast<Transaction>() ??
                  [];

          _log.info('SyncService',
              'Page $currentPage returned ${pageTransactions.length} transactions');
          allTransactions.addAll(pageTransactions);
          _log.info('SyncService',
              'Total transactions accumulated: ${allTransactions.length}');

          // Extract pagination info if available
          final pagination = result['pagination'] as Map<String, dynamic>?;
          if (pagination != null) {
            final prevTotalPages = totalPages;
            totalPages = pagination['total_pages'] as int? ?? 1;
            final totalCount = pagination['total_count'] as int? ?? 0;
            reportedTotalCount = pagination['total_count'] as int?;
            final currentPageFromApi =
                pagination['page'] as int? ?? currentPage;
            final perPageFromApi = pagination['per_page'] as int? ?? perPage;

            if (currentPageFromApi != currentPage) {
              _log.warning('SyncService',
                  'Pagination page mismatch: expected $currentPage, received $currentPageFromApi of $totalPages');
            }

            _log.info('SyncService',
                'Pagination info: page=$currentPageFromApi/$totalPages, per_page=$perPageFromApi, total_count=$totalCount');

            if (prevTotalPages != totalPages) {
              _log.info('SyncService',
                  'Total pages updated from $prevTotalPages to $totalPages');
            }
          } else {
            // No pagination info means this is the only page
            _log.warning('SyncService',
                'No pagination info in response - assuming single page');
            totalPages = currentPage;
            reportedTotalCount = null;
          }

          _log.info('SyncService',
              'Moving to next page (current: $currentPage, total: $totalPages)');
          currentPage++;
        } else {
          _log.error('SyncService',
              'Server returned error on page $currentPage: ${result['error']}');
          TelemetryService.instance.addBreadcrumb(
            'sync',
            'transactions_fetch_failed',
            data: {'page': currentPage},
          );
          return SyncResult(
            success: false,
            isUndecided: isUndecided(result),
            error: result['error'] as String? ?? 'Failed to sync from server',
          );
        }
      }

      _log.info('SyncService',
          '>>> Pagination loop completed. Fetched ${currentPage - 1} pages');
      _log.info('SyncService',
          '>>> Received total of ${allTransactions.length} transactions from server');

      // Update local cache with server data
      _log.info('SyncService', '========== UPDATING LOCAL CACHE ==========');
      await _offlineStorage.upsertTransactionsFromServer(
        allTransactions,
        accountId: accountId,
        isAbandoned: () => session.isOver,
      );

      final snapshot = ServerTransactionSnapshot(
        fetched: allTransactions,
        reportedTotalCount: reportedTotalCount,
        accountId: accountId,
        editCountAtStart: editCountAtStart,
      );
      final prunedCount =
          await pruneStaleTransactions(_offlineStorage, snapshot);
      if (!isForEmptiedCache(snapshot)) {
        DownloadedAccounts.instance.add(accountId);
      }
      _log.info('SyncService', 'Pruned $prunedCount stale transactions');

      _log.info(
          'SyncService', '========== SYNC FROM SERVER COMPLETE ==========');
      TelemetryService.instance.addBreadcrumb(
        'sync',
        'transactions_fetch_finished',
        data: {
          'page_count': currentPage - 1,
          'transaction_count': allTransactions.length,
        },
      );
      telemetrySucceeded = true;
      _lastSyncTime = DateTime.now();

      return SyncResult(
        success: true,
        syncedCount: allTransactions.length,
      );
    } catch (e, stackTrace) {
      _log.error(
        'SyncService',
        'syncFromServer failed with ${e.runtimeType}',
      );
      telemetryThrowable = e;
      await TelemetryService.instance.captureHandledException(
        e,
        stackTrace,
        operation: 'sync.transactions_fetch',
      );
      return SyncResult(
        success: false,
        error: e.toString(),
      );
    } finally {
      restoreOverwrittenFlags(editCountAtStart: editCountAtStart);
      await finishTelemetrySpan(
        success: telemetrySucceeded,
        throwable: telemetryThrowable,
      );
    }
  }

  /// Sync accounts from server and update local cache
  Future<SyncResult> syncAccounts(String accessToken) async {
    final session = Session.current; // fork
    try {
      final result =
          await _accountsService.getAllAccounts(accessToken: accessToken);
      if (session.isOver) return _signedOut();

      if (result['success'] == true) {
        final accountsList = result['accounts'] as List<dynamic>? ?? [];

        // Clear and update local account cache
        await _offlineStorage.clearAccounts();

        // The accounts list contains Account objects, not raw JSON
        for (final account in accountsList) {
          if (session.isOver) return _signedOut();
          await _offlineStorage.saveAccount(account);
        }

        notifyListeners();

        return SyncResult(
          success: true,
          syncedCount: accountsList.length,
        );
      } else {
        return SyncResult(
          success: false,
          error: result['error'] as String? ?? 'Failed to sync accounts',
        );
      }
    } catch (e) {
      return SyncResult(
        success: false,
        error: e.toString(),
      );
    }
  }

  /// Full sync - upload pending transactions, process pending deletes, and download from server
  Future<SyncResult> performFullSync(String accessToken) async =>
      (await _queue.add(SyncRequest.everything(accessToken))).ofEverything;

  // fork: ends early when nothing else would get an answer either
  Future<SyncOutcome> _run(SyncRequest request) async {
    final session = Session.current;
    final accessToken = request.accessToken;
    _syncError = null;
    TelemetryService.instance.addBreadcrumb('sync', 'sync_started');

    final deletions = await _syncPendingDeletesInternal(accessToken);
    if (session.isOver) return SyncOutcome.signedOut(request);

    final uploads = deletions.isUndecided
        ? null
        : await _syncPendingTransactionsInternal(accessToken);
    if (session.isOver) return SyncOutcome.signedOut(request);

    final isServerReached = uploads != null && !uploads.isUndecided;
    final transactions = isServerReached && request.downloadsTransactions
        ? await _downloadTransactions(
            accessToken: accessToken,
            accountId: request.accountId,
          )
        : null;
    if (session.isOver) return SyncOutcome.signedOut(request);

    final isStillReached = transactions != null && !transactions.isUndecided;
    final accounts = isStillReached && request.downloadsAccounts
        ? await syncAccounts(accessToken)
        : null;
    if (session.isOver) return SyncOutcome.signedOut(request);

    final outcome = SyncOutcome(
      request: request,
      deletions: deletions,
      uploads: uploads,
      transactions: transactions,
      accounts: accounts,
    );
    _syncError = outcome.ofEverything.error;
    TelemetryService.instance.addBreadcrumb(
      'sync',
      'sync_finished',
      data: {
        'full': request.downloadsAccounts,
        'success': _syncError == null,
        'delete_failures': deletions.failedCount ?? 0,
        'upload_failures': uploads?.failedCount ?? 0,
        'downloaded_count': transactions?.syncedCount ?? 0,
      },
    );
    return outcome;
  }

  /// Auto sync if online - to be called when app regains connectivity
  Future<void> autoSync(
      String accessToken, ConnectivityService connectivityService) async {
    if (connectivityService.isOnline && !isSyncing) {
      await performFullSync(accessToken);
    }
  }

  void clearSyncError() {
    _syncError = null;
    notifyListeners();
  }
}

class SyncResult {
  final bool success;
  final int? syncedCount;
  final int? failedCount;
  final String? error;

  /// fork: the server gave no answer, so what was not done is to be repeated.
  final bool isUndecided;

  SyncResult({
    required this.success,
    this.isUndecided = false,
    this.syncedCount,
    this.failedCount,
    this.error,
  });
}
