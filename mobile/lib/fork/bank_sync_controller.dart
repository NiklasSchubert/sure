import 'dart:async';

import 'package:flutter/foundation.dart';

import 'bank_sync_service.dart';

/// Asks Sure to fetch from the banks while the user is in the app. Sure throttles
/// and decides; this only re-asks once the server says the next fetch is due.
class BankSyncController extends ChangeNotifier {
  static const pollInterval = Duration(seconds: 2);
  static const maxPollDuration = Duration(seconds: 90);
  static const minRetryAfter = Duration(seconds: 30);

  final BankSyncService _service;
  final Future<String?> Function() _accessToken;
  final Future<void> Function() _refreshData;
  final bool Function() _isOnline;
  final DateTime Function() _now;

  bool _isSyncing = false;
  DateTime? _lastSyncedAt;
  bool _isActive = false;
  bool _isDisposed = false;
  Future<bool>? _inFlight;
  Timer? _retryTimer;

  BankSyncController({
    required BankSyncService service,
    required Future<String?> Function() accessToken,
    required Future<void> Function() refreshData,
    required bool Function() isOnline,
    DateTime Function() now = DateTime.now,
  })  : _service = service,
        _accessToken = accessToken,
        _refreshData = refreshData,
        _isOnline = isOnline,
        _now = now;

  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  Future<void> onAppActive() {
    _isActive = true;
    return _run(force: false);
  }

  void onAppInactive() {
    _isActive = false;
    _cancelRetry();
  }

  /// Completes once fresh bank data has been loaded, with true, or once there is
  /// nothing new to load, with false.
  Future<bool> refresh() => _run(force: true);

  Future<bool> _run({required bool force}) {
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;
    if (!_isOnline()) return Future.value(false);

    final run = _requestSync(force: force).whenComplete(() => _inFlight = null);
    _inFlight = run;
    return run;
  }

  Future<bool> _requestSync({required bool force}) async {
    final token = await _accessToken();
    if (token == null || _isDisposed) return false;

    final result = await _service.requestPresenceSync(accessToken: token, force: force);
    if (_isDisposed) return false;

    switch (result) {
      case PresenceSyncStarted(:final syncId, :final retryAfter):
        _cancelRetry();
        _setSyncing(true);
        await _waitUntilTerminal(token, syncId);
        if (_isDisposed) return false;
        await _refreshData();
        if (_isDisposed) return false;
        _lastSyncedAt = _now();
        _setSyncing(false);
        _scheduleRetry(retryAfter);
        return true;
      case PresenceSyncFresh(:final lastSyncAge, :final retryAfter):
        _lastSyncedAt = _now().subtract(lastSyncAge);
        notifyListeners();
        _scheduleRetry(retryAfter);
        return false;
      case PresenceSyncUnavailable() || PresenceSyncUnsupported() || PresenceSyncFailed():
        return false;
    }
  }

  Future<void> _waitUntilTerminal(String token, String syncId) async {
    final maxPolls = maxPollDuration.inMilliseconds ~/ pollInterval.inMilliseconds;
    for (var poll = 0; poll < maxPolls; poll++) {
      await Future<void>.delayed(pollInterval);
      if (_isDisposed) return;
      final isTerminal = await _service.isSyncTerminal(accessToken: token, syncId: syncId);
      if (isTerminal == true) return;
    }
  }

  void _setSyncing(bool value) {
    _isSyncing = value;
    notifyListeners();
  }

  void _scheduleRetry(Duration retryAfter) {
    _cancelRetry();
    if (!_isActive) return;

    final delay = retryAfter < minRetryAfter ? minRetryAfter : retryAfter;
    _retryTimer = Timer(delay, () => _run(force: false));
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  @override
  void dispose() {
    _isDisposed = true;
    _cancelRetry();
    super.dispose();
  }
}
