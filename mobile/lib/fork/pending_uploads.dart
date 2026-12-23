import '../models/offline_transaction.dart';
import '../models/transaction.dart';
import '../services/offline_storage_service.dart';
import '../services/transactions_service.dart';
import 'session.dart';

const _retryLaterStatuses = {408, 429, 502, 503, 504};

/// Whether the server did not decide on a request, so that it is to be repeated
/// unchanged: it was not reached, a proxy answered in its place, or the token
/// had expired.
bool isUndecided(Map<String, dynamic> answer) {
  final error = answer['error']?.toString() ?? '';
  return error == 'unauthorized' ||
      error.startsWith('Network error') ||
      _retryLaterStatuses.contains(answer['status_code']);
}

enum UploadState {
  sent,
  refused,

  /// It stays in the queue.
  undecided,

  /// Sent, undone or refused meanwhile.
  notWaiting,
}

typedef UploadAnswer = ({UploadState state, String? error});

/// Sends new transactions of the offline queue, each only once at a time.
class PendingUploads {
  PendingUploads._();

  static PendingUploads get instance => Session.current.keep(PendingUploads._);

  final _session = Session.current;
  final _underWay = <String, Future<UploadAnswer>>{};

  /// Completes once the queue knows the answer, for a second caller with the
  /// answer to the first.
  Future<UploadAnswer> upload(
    String localId, {
    required String accessToken,
    required TransactionsService service,
    required OfflineStorageService storage,
  }) {
    return _underWay[localId] ??= _upload(localId, accessToken, service, storage).whenComplete(() {
      _underWay.remove(localId);
    });
  }

  Future<UploadAnswer> _upload(
    String localId,
    String accessToken,
    TransactionsService service,
    OfflineStorageService storage,
  ) async {
    final queued = await storage.getTransactionByLocalId(localId);
    if (queued == null || !queued.isPending) return (state: UploadState.notWaiting, error: null);

    final answer = await service.createTransaction(
      accessToken: accessToken,
      accountId: queued.accountId,
      name: queued.name,
      date: queued.date,
      amount: queued.amount,
      currency: queued.currency,
      nature: queued.nature,
      notes: queued.notes,
      categoryId: queued.categoryId,
      merchantId: queued.merchantId,
      tagIds: queued.tagIds.isEmpty ? null : queued.tagIds,
      externalId: localId,
      source: TransactionsService.mobileIdempotencySource,
    );
    final error = answer['error']?.toString();
    if (_session.isOver) return (state: UploadState.undecided, error: error);

    final created = answer['transaction'];
    if (created is Transaction) {
      await storage.updateTransactionSyncStatus(
        localId: localId,
        syncStatus: SyncStatus.synced,
        serverId: created.id,
      );
      return (state: UploadState.sent, error: null);
    }
    if (isUndecided(answer)) return (state: UploadState.undecided, error: error);

    await storage.updateTransactionSyncStatus(localId: localId, syncStatus: SyncStatus.failed);
    return (state: UploadState.refused, error: error);
  }
}
