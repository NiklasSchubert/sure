import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models/offline_transaction.dart';
import '../providers/accounts_provider.dart';
import '../services/connectivity_service.dart';
import '../services/log_service.dart';
import '../services/sync_service.dart';
import 'downloaded_accounts.dart';
import 'failed_upload.dart';
import 'sync_queue.dart';
import 'unsent_changes.dart';

enum SyncBannerKind { offline, syncing, failed, refused, unsent, synced }

/// [count] changes wait to be sent, or were refused.
typedef SyncBannerState = ({SyncBannerKind kind, int count});

/// Decides what the banner under the header says, and sends what waits on the
/// phone when the app comes back or gets a connection.
class SyncBannerController extends ChangeNotifier {
  /// A sync nobody asked for, or a change on its way to the server, may take
  /// this long without a word.
  static const quietTime = Duration(seconds: 3);
  static const syncedTime = Duration(seconds: 4);

  final SyncService _sync;
  final ConnectivityService _connectivity;
  final Listenable _transactions;
  final AccountsProvider _accounts;
  final Future<void> Function() _syncEverything;

  SyncBannerState? _state;
  int _userSyncs = 0;
  int _waiting = 0;
  int _refused = 0;
  bool _isWaitingLong = false;
  bool _isSyncingLong = false;
  bool _isSynced = false;
  bool _hasSent = false;
  bool _wasOffline;
  bool _isDisposed = false;

  /// The last download that failed, until one of the same transactions works.
  SyncRequest? _failed;
  SyncOutcome? _lastOutcome;

  /// Whether the last download since the user asked for one worked.
  bool? _hasUserSyncWorked;

  Timer? _waitingTimer;
  Timer? _syncingTimer;
  Timer? _syncedTimer;

  /// [transactions] announces changes to the cached ones.
  SyncBannerController({
    required SyncService sync,
    required ConnectivityService connectivity,
    required Listenable transactions,
    required AccountsProvider accounts,
    required Future<void> Function() syncEverything,
  })  : _sync = sync,
        _connectivity = connectivity,
        _transactions = transactions,
        _accounts = accounts,
        _syncEverything = syncEverything,
        _wasOffline = connectivity.isOffline {
    _lastOutcome = sync.lastOutcome;
    _sync.addListener(_onSyncChanged);
    _connectivity.addListener(_onConnectivityChanged);
    _transactions.addListener(_countUnsent);
    _accounts.addListener(_update);
    _update();
  }

  /// Null when there is nothing to say.
  SyncBannerState? get state => _state;

  @override
  void dispose() {
    _isDisposed = true;
    _sync.removeListener(_onSyncChanged);
    _connectivity.removeListener(_onConnectivityChanged);
    _transactions.removeListener(_countUnsent);
    _accounts.removeListener(_update);
    _waitingTimer?.cancel();
    _syncingTimer?.cancel();
    _syncedTimer?.cancel();
    super.dispose();
  }

  /// Sends what an earlier run of the app left behind.
  Future<void> sendLeftovers() async {
    await _countUnsent();
    if (_waiting > 0) await _syncQuietly();
  }

  /// Makes up for what could not be sent or loaded while the server was out of
  /// reach. Does nothing when there is no such thing.
  Future<void> catchUp() async {
    await _countUnsent();
    final hasNothing = !_sync.isSyncing && !DownloadedAccounts.instance.covers(null);
    final isOutdated = _failed != null || _accounts.needsReload;
    if (_waiting > 0 || isOutdated || hasNothing) await _syncQuietly();
  }

  Future<void> _syncQuietly() async {
    if (_isDisposed || _connectivity.isOffline) return;
    await _syncEverything();
  }

  Future<void> syncNow() async {
    if (_userSyncs > 0) return;
    await follow(_syncEverything);
  }

  /// Runs a [sync] the user asked for and shows how it goes.
  Future<void> follow(Future<void> Function() sync) async {
    if (_userSyncs == 0) _hasUserSyncWorked = null;
    _userSyncs++;
    _isSynced = false;
    _update();
    try {
      await sync();
    } catch (e) {
      LogService.instance.error('SyncBanner', 'A sync failed with ${e.runtimeType}');
      _hasUserSyncWorked = false;
    } finally {
      _userSyncs--;
      if (!_isDisposed) await _finishUserSync();
    }
  }

  /// [follow], also where no banner is.
  static Future<void> followIn(BuildContext context, Future<void> Function() sync) {
    final controller = context.read<SyncBannerController?>();
    return controller == null ? sync() : controller.follow(sync);
  }

  Future<void> _finishUserSync() async {
    await _countUnsent();
    if (_isDisposed || _userSyncs > 0) return;

    final hasWorked = _hasUserSyncWorked ?? false;
    if (hasWorked && !_hasFailed) {
      _showSynced();
    } else if (!hasWorked) {
      _failed ??= const SyncRequest.everything('');
    }
    _update();
  }

  void _onSyncChanged() {
    final outcome = _sync.lastOutcome;
    if (outcome != null && !identical(outcome, _lastOutcome)) {
      _lastOutcome = outcome;
      _note(outcome);
    }

    if (_sync.isSyncing) {
      _syncingTimer ??= Timer(quietTime, () {
        _isSyncingLong = true;
        _update();
      });
    } else {
      _syncingTimer?.cancel();
      _syncingTimer = null;
      if (_isSyncingLong && !_hasFailed) _showSynced();
      _isSyncingLong = false;
    }
    _update();
    unawaited(_countUnsent());
  }

  void _note(SyncOutcome outcome) {
    if (outcome.isSignedOut) return;
    if ((outcome.ofUploads.syncedCount ?? 0) > 0) _hasSent = true;

    final request = outcome.request;
    if (!request.downloadsTransactions) return;
    // Transactions the server refused have a state of their own
    final hasWorked = outcome.ofTransactions.success &&
        (outcome.deletions?.success ?? true) &&
        (outcome.accounts?.success ?? true);
    _hasUserSyncWorked = hasWorked;

    final failed = _failed;
    if (!hasWorked) {
      _failed = request;
    } else if (failed != null && request.coversTransactionsOf(failed)) {
      _failed = null;
    }
  }

  void _onConnectivityChanged() {
    final isBack = _wasOffline && _connectivity.isOnline;
    _wasOffline = _connectivity.isOffline;
    _update();
    if (isBack) unawaited(catchUp());
  }

  Future<void> _countUnsent() async {
    final List<OfflineTransaction> unsent;
    try {
      unsent = await loadUnsentChanges();
    } catch (e) {
      LogService.instance.warning('SyncBanner', 'Could not count changes: ${e.runtimeType}');
      return;
    }
    if (_isDisposed) return;

    _refused = unsent.where(isFailedUpload).length;
    _waiting = unsent.where((t) => !t.hasFailed).length;
    if (_waiting > 0) {
      _waitingTimer ??= Timer(quietTime, () {
        _isWaitingLong = true;
        _update();
      });
    } else {
      _waitingTimer?.cancel();
      _waitingTimer = null;
      if (_isWaitingLong && _hasSent) _showSynced();
      _isWaitingLong = false;
      _hasSent = false;
    }
    _update();
  }

  void _showSynced() {
    _isSynced = true;
    _syncedTimer?.cancel();
    _syncedTimer = Timer(syncedTime, () {
      _isSynced = false;
      _update();
    });
  }

  bool get _hasFailed => _failed != null || _accounts.hasLoadFailed;

  // The dashboard then has nothing but the error, and the other tabs one of
  // their own
  bool get _isFailureShownElsewhere {
    final isAboutToShow = _accounts.isInitializing || _accounts.isLoading;
    return _accounts.accounts.isEmpty && (isAboutToShow || _accounts.errorMessage != null);
  }

  SyncBannerState? get _currentState {
    if (_connectivity.isOffline) return (kind: SyncBannerKind.offline, count: _waiting);
    if (_userSyncs > 0 || _isSyncingLong) return (kind: SyncBannerKind.syncing, count: 0);
    if (_hasFailed && !_isFailureShownElsewhere) {
      return (kind: SyncBannerKind.failed, count: _waiting);
    }
    if (_refused > 0) return (kind: SyncBannerKind.refused, count: _refused);
    if (_waiting > 0 && _isWaitingLong) return (kind: SyncBannerKind.unsent, count: _waiting);
    if (_isSynced) return (kind: SyncBannerKind.synced, count: 0);
    return null;
  }

  void _update() {
    final next = _currentState;
    if (_isDisposed || next == _state) return;
    _state = next;
    notifyListeners();
  }
}
