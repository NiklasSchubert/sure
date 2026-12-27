import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../providers/accounts_provider.dart';
import '../providers/auth_provider.dart';
import 'api/fork_api_client.dart';
import 'session.dart';

/// The server's background job that updates an account's balances and holdings.
class RecalculationJob {
  /// Null when the account never had one.
  final String? id;
  final String? status;
  final bool isInProgress;

  const RecalculationJob({required this.id, required this.status, required this.isInProgress});

  /// It has not started, so it has not read the entries yet.
  bool get isWaiting => status == 'pending';
  bool get hasCompleted => status == 'completed';
}

class RecalculationService {
  final ForkApiClient _api;

  RecalculationService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// @throws [ForkApiException]
  Future<RecalculationJob> fetchLatest({
    required String accessToken,
    required String accountId,
  }) async =>
      _job(await _api.get(_path(accountId), accessToken: accessToken));

  /// Answers with the one in progress, if there is one.
  ///
  /// @throws [ForkApiException]
  Future<RecalculationJob> start({
    required String accessToken,
    required String accountId,
  }) async =>
      _job(await _api.post(_path(accountId), accessToken: accessToken));

  /// The account's balance as the server formats it.
  ///
  /// @throws [ForkApiException]
  Future<String> fetchBalance({required String accessToken, required String accountId}) async {
    final body = await _api.get(_accountPath(accountId), accessToken: accessToken);
    final balance = body is Map ? body['balance'] : null;
    if (balance is! String) throw const ForkApiException(200);
    return balance;
  }

  static String _accountPath(String accountId) =>
      '/api/v1/accounts/${Uri.encodeComponent(accountId)}';

  static String _path(String accountId) => '${_accountPath(accountId)}/recalculation';

  static RecalculationJob _job(Object? body) {
    if (body is! Map) throw const ForkApiException(200);
    return RecalculationJob(
      id: body['id']?.toString(),
      status: body['status']?.toString(),
      isInProgress: body['in_progress'] == true,
    );
  }
}

/// A write got no usable answer, so it may or may not have been carried out.
class UnconfirmedWriteException implements Exception {
  const UnconfirmedWriteException();
}

enum RecalculationState {
  running,

  /// It failed, takes too long, or its balance could not be loaded, so the one
  /// shown may be old.
  overdue,
}

const _maxLoadingWait = Duration(seconds: 30);

/// Waits for a load of the accounts that is running, if there is one.
Future<void> untilAccountsAreLoaded(AccountsProvider accounts) async {
  // Again, as another account's recalculation may have begun a load meanwhile
  while (accounts.isLoading) {
    final loaded = Completer<bool>();
    void check() {
      if (!accounts.isLoading && !loaded.isCompleted) loaded.complete(true);
    }

    accounts.addListener(check);
    final hasLoaded = await loaded.future.timeout(_maxLoadingWait, onTimeout: () => false);
    accounts.removeListener(check);
    if (!hasLoaded) return;
  }
}

/// Follows what the server recalculates after a change to an account's entries,
/// and loads the accounts once it is done. Works on after the screen that made
/// the change is gone.
class AccountRecalculations extends ChangeNotifier {
  static const _maxWait = Duration(seconds: 90);
  static const _longestPause = 5;

  final AccountsProvider _accounts;
  final RecalculationService _service;

  /// Null when nobody is signed in.
  final String? Function() _signedInUser;
  final Future<void> Function(Duration duration) _pause;

  final _runs = <String, Object>{};
  final _states = <String, RecalculationState>{};
  final _revisions = <String, int>{};
  final Session _session = Session.current;

  AccountRecalculations({
    required AccountsProvider accounts,
    required String? Function() signedInUser,
    RecalculationService? service,
    Future<void> Function(Duration duration) pause = Future<void>.delayed,
  })  : _accounts = accounts,
        _signedInUser = signedInUser,
        _service = service ?? RecalculationService(),
        _pause = pause;

  /// The same one for every screen.
  factory AccountRecalculations.of(BuildContext context) {
    final accounts = context.read<AccountsProvider>();
    final auth = context.read<AuthProvider>();
    return Session.current.keep(
      () => AccountRecalculations(accounts: accounts, signedInUser: () => signedInUserOf(auth)),
      owner: accounts,
    );
  }

  /// Null outside a signed-in session, which has no accounts.
  static AccountRecalculations? maybeOf(BuildContext context) {
    final hasAccounts =
        context.read<AccountsProvider?>() != null && context.read<AuthProvider?>() != null;
    return hasAccounts ? AccountRecalculations.of(context) : null;
  }

  /// The accounts whose shown balance may be old.
  Set<String> get unsettledAccountIds => _states.keys.toSet();

  /// Null when nothing speaks against the balance the server sent last.
  RecalculationState? stateOf(String accountId) => _states[accountId];

  /// Counts the finished ones.
  int revisionOf(String accountId) => _revisions[accountId] ?? 0;

  /// Sends a change to entries of the accounts, then follows the recalculation
  /// of each in the background.
  ///
  /// @throws [ForkApiException] when nothing was changed
  /// @throws [UnconfirmedWriteException]
  Future<T> write<T>({
    required String accessToken,
    required Set<String> accountIds,
    required Future<T> Function() request,
  }) async {
    final before = await _latestJobs(accessToken, accountIds);
    void follow({required bool isConfirmed}) {
      for (final MapEntry(key: accountId, value: job) in before.entries) {
        unawaited(_follow(accessToken, accountId, before: job, isConfirmed: isConfirmed));
      }
    }

    try {
      final answer = await request();
      follow(isConfirmed: true);
      return answer;
    } on ForkApiException catch (e) {
      if (!e.mayHaveSucceeded) rethrow;
      follow(isConfirmed: false);
      throw const UnconfirmedWriteException();
    }
  }

  Future<Map<String, RecalculationJob>> _latestJobs(
    String accessToken,
    Set<String> accountIds,
  ) async {
    try {
      return {
        for (final accountId in accountIds)
          accountId: await _service.fetchLatest(accessToken: accessToken, accountId: accountId),
      };
    } on ForkApiException catch (e) {
      // The change waits for this answer
      if (e.isNetworkError) throw const ForkApiException.neverSent(isWrite: true);
      rethrow;
    }
  }

  /// @throws [ForkApiException]
  Future<void> restart({required String accessToken, required String accountId}) async {
    final started = await _service.start(accessToken: accessToken, accountId: accountId);
    unawaited(_follow(
      accessToken,
      accountId,
      before: started,
      includingId: started.isWaiting ? started.id : null,
      isConfirmed: true,
    ));
  }

  /// Has the accounts recalculated after a change that is already saved. Never
  /// throws: a balance that cannot be recalculated is marked as overdue.
  Future<void> recalculate({
    required String accessToken,
    required Set<String> accountIds,
  }) =>
      Future.wait([
        for (final accountId in accountIds) _recalculate(accessToken, accountId),
      ]);

  Future<void> _recalculate(String accessToken, String accountId) async {
    try {
      await restart(accessToken: accessToken, accountId: accountId);
    } on ForkApiException catch (e) {
      // A server without the endpoint could never clear the mark
      if (e.statusCode == 404) return;
      _runs[accountId] = Object();
      _states[accountId] = RecalculationState.overdue;
      notifyListeners();
    }
  }

  Future<void> _follow(
    String accessToken,
    String accountId, {
    required RecalculationJob before,
    required bool isConfirmed,
    String? includingId,
  }) async {
    final run = Object();
    final user = _signedInUser();
    // An earlier change that is not in the balance yet needs a job in any case
    final wasUnsettled = _states.containsKey(accountId);
    _runs[accountId] = run;
    _states[accountId] = RecalculationState.running;
    notifyListeners();

    bool isLatest() => _runs[accountId] == run;
    bool isSignedIn() => !_session.isOver && user != null && user == _signedInUser();
    bool isWanted() => isLatest() && isSignedIn();

    final isRecalculated = await _waitForEnd(
      accessToken,
      accountId,
      before: before,
      includingId: includingId,
      isConfirmed: isConfirmed,
      wasUnsettled: wasUnsettled,
      isWanted: isWanted,
    );
    final isShown =
        isRecalculated && isWanted() && await _loadBalance(accessToken, accountId, isWanted);
    if (!isLatest()) return;

    if (isShown || !isSignedIn()) {
      _states.remove(accountId);
    } else {
      _states[accountId] = RecalculationState.overdue;
    }
    _revisions[accountId] = revisionOf(accountId) + 1;
    notifyListeners();
  }

  /// Whether the balances now include the change. [includingId] is a job already
  /// known to include it.
  Future<bool> _waitForEnd(
    String accessToken,
    String accountId, {
    required RecalculationJob before,
    required bool isConfirmed,
    required bool wasUnsettled,
    String? includingId,
    required bool Function() isWanted,
  }) async {
    // A job reads the entries when it starts. Only one that still waited after
    // the change is sure to have read it: one first seen running can have begun
    // before, as the server starts no second job beside it.
    var provenId = includingId;
    void note(RecalculationJob job) {
      if (job.isWaiting) provenId = job.id;
    }

    var waited = Duration.zero;
    for (var poll = 0; waited < _maxWait; poll++) {
      final pause = Duration(seconds: min(poll, _longestPause));
      if (poll > 0) await _pause(pause);
      waited += pause;
      if (!isWanted()) return false;

      try {
        final latest = await _service.fetchLatest(accessToken: accessToken, accountId: accountId);
        note(latest);
        if (latest.isInProgress) continue;
        if (latest.id != null && latest.id == provenId) return latest.hasCompleted;

        final isUnchanged = !before.isInProgress && latest.id == before.id;
        if (isUnchanged && isConfirmed && !wasUnsettled) return true;
        // The change may still be on its way
        if (isUnchanged && !isConfirmed) continue;

        note(await _service.start(accessToken: accessToken, accountId: accountId));
      } on ForkApiException catch (e) {
        if (!e.isNetworkError && !e.mayHaveSucceeded) return false;
      }
    }
    return false;
  }

  /// Whether the app now shows the balance the server has. The provider keeps
  /// the cached accounts when it fails, without saying so.
  Future<bool> _loadBalance(
    String accessToken,
    String accountId,
    bool Function() isWanted,
  ) async {
    // A load that began earlier would put the old balance back
    await untilAccountsAreLoaded(_accounts);
    if (!isWanted()) return false;
    await _accounts.fetchAccounts(accessToken: accessToken, forceSync: true);

    try {
      final balance = await _service.fetchBalance(accessToken: accessToken, accountId: accountId);
      return _accounts.accounts
          .where((account) => account.id == accountId)
          .every((account) => account.balance == balance);
    } on ForkApiException {
      return false;
    }
  }
}
