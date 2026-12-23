import 'dart:async';

import '../services/log_service.dart';
import '../services/sync_service.dart';
import 'session.dart';

/// What a run does after sending the changes that wait on the phone.
class SyncRequest {
  final String accessToken;
  final bool downloadsTransactions;

  /// The only account to download; null for all of them.
  final String? accountId;
  final bool downloadsAccounts;

  const SyncRequest.uploads(this.accessToken)
      : downloadsTransactions = false,
        accountId = null,
        downloadsAccounts = false;

  const SyncRequest.transactions(this.accessToken, {this.accountId})
      : downloadsTransactions = true,
        downloadsAccounts = false;

  const SyncRequest.everything(this.accessToken)
      : downloadsTransactions = true,
        accountId = null,
        downloadsAccounts = true;

  const SyncRequest._({
    required this.accessToken,
    required this.downloadsTransactions,
    required this.accountId,
    required this.downloadsAccounts,
  });

  bool coversTransactionsOf(SyncRequest other) {
    if (!other.downloadsTransactions) return true;
    return downloadsTransactions && (accountId == null || accountId == other.accountId);
  }

  /// One request that does the work of both, with the token of [later].
  SyncRequest joinedBy(SyncRequest later) {
    return SyncRequest._(
      accessToken: later.accessToken,
      downloadsTransactions: downloadsTransactions || later.downloadsTransactions,
      accountId: _accountCoveringBoth(later),
      downloadsAccounts: downloadsAccounts || later.downloadsAccounts,
    );
  }

  String? _accountCoveringBoth(SyncRequest later) {
    if (!later.downloadsTransactions) return accountId;
    if (!downloadsTransactions) return later.accountId;
    return accountId == later.accountId ? accountId : null;
  }
}

/// How each part of a run went. What it did not get to is null.
class SyncOutcome {
  final SyncRequest request;
  final SyncResult? deletions;
  final SyncResult? uploads;
  final SyncResult? transactions;
  final SyncResult? accounts;
  final bool isSignedOut;

  const SyncOutcome({
    required this.request,
    this.deletions,
    this.uploads,
    this.transactions,
    this.accounts,
  }) : isSignedOut = false;

  const SyncOutcome.signedOut(this.request)
      : deletions = null,
        uploads = null,
        transactions = null,
        accounts = null,
        isSignedOut = true;

  Iterable<SyncResult> get _parts => [deletions, uploads, transactions, accounts].nonNulls;

  String? get _error => _parts.map((part) => part.error).nonNulls.firstOrNull;

  SyncResult get ofUploads => _sum([deletions, uploads].nonNulls);

  /// Failed when an earlier part kept it from being downloaded.
  SyncResult get ofTransactions => transactions ?? SyncResult(success: false, error: _error);

  SyncResult get ofEverything => _sum(_parts, isComplete: transactions != null && accounts != null);

  SyncResult _sum(Iterable<SyncResult> parts, {bool isComplete = true}) {
    int total(int? Function(SyncResult) count) =>
        parts.fold(0, (sum, part) => sum + (count(part) ?? 0));
    final areAllSuccessful = !isSignedOut && parts.every((part) => part.success);
    return SyncResult(
      success: isComplete && areAllSuccessful,
      syncedCount: total((part) => part == accounts ? 0 : part.syncedCount),
      failedCount: total((part) => part.failedCount),
      error: _error,
      isUndecided: parts.any((part) => part.isUndecided),
    );
  }
}

class _Waiting {
  final Session session = Session.current;
  final done = Completer<SyncOutcome>();
  SyncRequest request;

  _Waiting(this.request);
}

/// Has one sync run at a time. What is asked for meanwhile shares one more run
/// afterwards: the one under way may have read the server before the change
/// that a caller wants to see.
class SyncQueue {
  final Future<SyncOutcome> Function(SyncRequest request) _run;
  final void Function() _onChanged;

  _Waiting? _next;
  bool _isBusy = false;
  SyncOutcome? _lastOutcome;

  SyncQueue({
    required Future<SyncOutcome> Function(SyncRequest request) run,
    required void Function() onChanged,
  })  : _run = run,
        _onChanged = onChanged;

  bool get isBusy => _isBusy;

  /// Of the last run that ended.
  SyncOutcome? get lastOutcome => _lastOutcome;

  Future<SyncOutcome> add(SyncRequest request) {
    final next = _next;
    if (next != null && next.session == Session.current) {
      next.request = next.request.joinedBy(request);
      return next.done.future;
    }

    next?.done.complete(SyncOutcome.signedOut(next.request));
    final added = _next = _Waiting(request);
    if (!_isBusy) unawaited(_work());
    return added.done.future;
  }

  Future<void> _work() async {
    _isBusy = true;
    _onChanged();
    for (var next = _next; next != null; next = _next) {
      _next = null;
      final outcome = await _attempt(next);
      _lastOutcome = outcome;
      _isBusy = _next != null;
      _onChanged();
      next.done.complete(outcome);
    }
  }

  Future<SyncOutcome> _attempt(_Waiting waiting) async {
    final request = waiting.request;
    if (waiting.session.isOver) return SyncOutcome.signedOut(request);
    try {
      return await _run(request);
    } catch (e) {
      LogService.instance.error('SyncQueue', 'A sync failed with ${e.runtimeType}');
      final failure = SyncResult(success: false, error: e.toString());
      return SyncOutcome(request: request, transactions: failure);
    }
  }
}
