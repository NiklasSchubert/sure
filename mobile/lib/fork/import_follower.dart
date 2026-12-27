import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/accounts_provider.dart';
import '../providers/auth_provider.dart';
import '../services/log_service.dart';
import 'account_recalculation.dart';
import 'api/fork_api_client.dart';
import 'automatic_import.dart';
import 'bills_payment_publisher.dart';
import 'budget_widget_refresh.dart';
import 'category_change_publisher.dart';
import 'category_edit_service.dart';
import 'merchant_change_publisher.dart';
import 'merchant_edit_service.dart';
import 'session.dart';
import 'tag_change_publisher.dart';

typedef RefreshAfterImport = Future<void> Function(String accessToken, ImportResult result);

/// Follows the server's background job after an import was published, and brings
/// accounts, transactions and budgets up to date once it is done. Works on after
/// the screen is gone.
class ImportFollower extends ChangeNotifier {
  static const _maxWait = Duration(minutes: 10);
  static const _longestPause = 5;
  static const _overduePause = Duration(minutes: 1);

  /// How long a request without an answer may still take to arrive.
  static const _maxArrival = Duration(minutes: 2);

  final AutomaticImportService _service;
  final AccountRecalculations _recalculations;

  /// Loads the accounts, categories, tags and merchants the import may have
  /// created or removed.
  final Future<void> Function(String accessToken) _refreshRecords;
  final RefreshAfterImport _refreshTransactions;

  /// Null when nobody is signed in.
  final String? Function() _signedInUser;
  final Future<String?> Function() _newAccessToken;
  final Future<void> Function(Duration duration) _pause;

  final _imports = <String, AutomaticImport>{};
  final _followed = <String>{};
  final _overdue = <String>{};
  final _refreshing = <String>{};

  /// Seen before they were done, so the app has not been refreshed for them.
  final _unfinished = <String>{};
  final _arriving = <String>{};
  final Session _session = Session.current;

  ImportFollower({
    required AutomaticImportService service,
    required AccountRecalculations recalculations,
    required Future<void> Function(String accessToken) refreshRecords,
    required RefreshAfterImport refreshTransactions,
    required String? Function() signedInUser,
    required Future<String?> Function() newAccessToken,
    Future<void> Function(Duration duration) pause = Future<void>.delayed,
  })  : _service = service,
        _recalculations = recalculations,
        _refreshRecords = refreshRecords,
        _refreshTransactions = refreshTransactions,
        _signedInUser = signedInUser,
        _newAccessToken = newAccessToken,
        _pause = pause {
    _recalculations.addListener(notifyListeners);
  }

  /// The same one for every screen.
  factory ImportFollower.of(BuildContext context) => Session.current.keep(
        () => ImportFollower._create(context),
        owner: context.read<AccountsProvider>(),
      );

  factory ImportFollower._create(BuildContext context) {
    final auth = context.read<AuthProvider>();
    final categories = CategoryChangePublisher.of(context);
    final tags = TagChangePublisher.of(context);
    final merchants = MerchantChangePublisher.of(context);
    final accounts = context.read<AccountsProvider>();
    final transactions = LinkedPaymentPublisher.of(context);
    return ImportFollower(
      service: AutomaticImportService(),
      recalculations: AccountRecalculations.of(context),
      signedInUser: () => signedInUserOf(auth),
      newAccessToken: auth.getValidAccessToken,
      refreshRecords: (accessToken) async {
        await accounts.fetchAccounts(accessToken: accessToken, forceSync: true);
        final all = await CategoryEditService().fetchAll(accessToken: accessToken);
        await categories.publish(accessToken: accessToken, categories: all, replacements: const {});
        await tags.refresh(accessToken: accessToken);
        await merchants.catchUp(
          accessToken: accessToken,
          merchants: await MerchantEditService().fetchAll(accessToken: accessToken),
        );
      },
      refreshTransactions: (accessToken, result) => Future.wait([
        transactions.publish(accessToken),
        refreshBudgetWidgetsAfterChange(
          shown: null,
          changedMonth: result.startDate ?? DateTime.now(),
          accessToken: () async => accessToken,
        ),
      ]),
    );
  }

  @override
  void dispose() {
    _recalculations.removeListener(notifyListeners);
    super.dispose();
  }

  /// What was last heard of an import followed here.
  AutomaticImport? latestOf(String id) => _imports[id];

  bool isFollowing(String id) => _followed.contains(id);

  /// The job takes longer than it should.
  bool isOverdue(String id) => _overdue.contains(id);

  /// Whether balances, transactions or budgets may still show the time before
  /// the import.
  bool isRefreshing(AutomaticImport import) =>
      _refreshing.contains(import.id) ||
      _hasAccountIn(import, RecalculationState.running);

  bool hasOutdatedBalances(AutomaticImport import) =>
      _hasAccountIn(import, RecalculationState.overdue);

  bool _hasAccountIn(AutomaticImport import, RecalculationState state) =>
      import.result?.accountIds.any((id) => _recalculations.stateOf(id) == state) ?? false;

  /// Publishes the import and follows it. When the answer gets lost, asks what
  /// became of it.
  ///
  /// @throws [ForkApiException] when it is not known to be published
  Future<void> publish({required String accessToken, required String id}) async {
    _unfinished.add(id);
    try {
      final published = await _service.publish(accessToken: accessToken, id: id);
      follow(accessToken: accessToken, import: published);
    } on ForkApiException catch (e) {
      if (!e.mayHaveSucceeded) rethrow;
      final import = await _tryToFetch(accessToken, id);
      final hasArrived =
          import?.status == ImportStatus.importing || import?.status == ImportStatus.complete;
      if (import == null || !hasArrived) {
        unawaited(_awaitArrival(accessToken, id));
        rethrow;
      }
      follow(accessToken: accessToken, import: import);
    }
  }

  Future<AutomaticImport?> _tryToFetch(String accessToken, String id) async {
    try {
      return await _service.fetch(accessToken: accessToken, id: id);
    } on ForkApiException {
      return null;
    }
  }

  /// Undoes a finished import and follows that.
  ///
  /// @throws [ForkApiException]
  Future<void> revert({required String accessToken, required AutomaticImport import}) async {
    final id = import.id;
    _unfinished.add(id);
    try {
      final reverting = await _service.revert(accessToken: accessToken, id: id);
      follow(accessToken: accessToken, import: reverting, undone: import.result);
    } on ForkApiException catch (e) {
      if (!e.mayHaveSucceeded) rethrow;
      final latest = await _tryToFetch(accessToken, id);
      final hasArrived =
          latest?.status == ImportStatus.reverting || latest?.status == ImportStatus.pending;
      if (latest == null || !hasArrived) rethrow;
      follow(accessToken: accessToken, import: latest, undone: import.result);
    }
  }

  static bool _isRunning(ImportStatus status) =>
      status == ImportStatus.importing || status == ImportStatus.reverting;

  /// Whether it is running or has saved transactions.
  static bool _isUnderWay(AutomaticImport import) =>
      _isRunning(import.status) || import.isDataCommitted;

  /// Follows the import should the server turn out to have been asked after all.
  Future<void> _awaitArrival(String accessToken, String id) async {
    if (!_arriving.add(id)) return;
    final user = _signedInUser();
    var waited = Duration.zero;
    var answered = Duration.zero;
    try {
      while (answered < _maxArrival) {
        final pause = waited < _maxWait ? const Duration(seconds: _longestPause) : _overduePause;
        await _pause(pause);
        waited += pause;
        final isSignedIn = !_session.isOver && user != null && user == _signedInUser();
        if (!isSignedIn || isFollowing(id) || !_unfinished.contains(id)) return;

        final token = await _newAccessToken() ?? accessToken;
        final import = await _tryToFetch(token, id);
        if (import == null) continue;
        if (_isUnderWay(import)) return follow(accessToken: token, import: import);
        answered += pause;
      }
    } finally {
      _arriving.remove(id);
    }
  }

  /// Follows an import from the list that is running, or that was done without
  /// the app having noticed.
  Future<void> catchUp({required String accessToken, required ImportSummary listed}) async {
    final id = listed.id;
    final isWaiting = listed.status == ImportStatus.pending;
    // The list can be older than what is known here
    final isOutdated = listed.status == ImportStatus.importing &&
        latestOf(id)?.status == ImportStatus.complete;
    final isRunning = _isRunning(listed.status) && !isOutdated;
    if (isWaiting || isRunning) _unfinished.add(id);
    if (isWaiting || isFollowing(id) || !_unfinished.contains(id)) return;

    final import = await _tryToFetch(accessToken, id);
    if (import != null) followIfUnfinished(accessToken: accessToken, import: import);
  }

  /// Does nothing for an import the app has been refreshed for.
  void followIfUnfinished({required String accessToken, required AutomaticImport import}) {
    final isDone = import.isDataCommitted;
    if (!isDone) _unfinished.add(import.id);
    if (_isUnderWay(import) && _unfinished.contains(import.id)) {
      follow(accessToken: accessToken, import: import);
    }
  }

  /// [undone] is what a reverted import had added.
  void follow({
    required String accessToken,
    required AutomaticImport import,
    ImportResult? undone,
  }) {
    if (!_followed.add(import.id)) return;
    _overdue.remove(import.id);
    unawaited(_follow(accessToken, import, undone));
  }

  Future<void> _follow(
    String accessToken,
    AutomaticImport published,
    ImportResult? undone,
  ) async {
    final id = published.id;
    final user = _signedInUser();
    bool isSignedIn() => !_session.isOver && user != null && user == _signedInUser();

    var token = accessToken;
    var import = published;
    var waited = Duration.zero;
    _note(import);
    try {
      for (var poll = 1; _isRunning(import.status); poll++) {
        final isOverdue = waited >= _maxWait;
        if (isOverdue && _overdue.add(id)) notifyListeners();
        // The server gives up on a lost job after some hours, so this ends
        final pause = isOverdue ? _overduePause : Duration(seconds: min(poll, _longestPause));
        await _pause(pause);
        waited += pause;
        if (!isSignedIn()) return;

        try {
          import = await _service.fetch(accessToken: token, id: id);
          _note(import);
        } on ForkApiException catch (e) {
          if (e.isUnauthorized) {
            token = await _newAccessToken() ?? token;
          } else if (e.statusCode == 403 || e.statusCode == 404) {
            _overdue.add(id);
            return;
          }
        }
      }

      _overdue.remove(id);
      _unfinished.remove(id);
      final wasReverting = undone != null || published.status == ImportStatus.reverting;
      final isReverted = wasReverting && import.status == ImportStatus.pending;
      final result = isReverted ? undone ?? ImportResult.unknown : import.result;
      if (result != null && isSignedIn()) await _refreshApp(token, id, result, isSignedIn);
    } finally {
      _followed.remove(id);
      _refreshing.remove(id);
      if (!isSignedIn()) _imports.remove(id);
      notifyListeners();
    }
  }

  void _note(AutomaticImport import) {
    _imports[import.id] = import;
    if (import.result != null) _refreshing.add(import.id);
    notifyListeners();
  }

  Future<void> _refreshApp(
    String accessToken,
    String id,
    ImportResult result,
    bool Function() isSignedIn,
  ) async {
    // Side by side, so that a slow request does not keep old data on screen
    await Future.wait([
      for (final accountId in result.accountIds)
        _attempt(() => _recalculations.restart(accessToken: accessToken, accountId: accountId)),
      _attempt(() => _refreshRecords(accessToken)),
      _attempt(() => _refreshTransactions(accessToken, result)),
    ]);
    await _untilRecalculated(result.accountIds);
    // The server matches transfers and applies rules afterwards
    if (isSignedIn()) await _attempt(() => _refreshTransactions(accessToken, result));
  }

  Future<void> _untilRecalculated(Set<String> accountIds) async {
    bool isRunning() =>
        accountIds.any((id) => _recalculations.stateOf(id) == RecalculationState.running);
    if (!isRunning()) return;

    final finished = Completer<void>();
    void check() {
      if (!isRunning() && !finished.isCompleted) finished.complete();
    }

    _recalculations.addListener(check);
    await finished.future;
    _recalculations.removeListener(check);
  }

  // The import itself is done, so what cannot be loaded now comes with the next sync
  static Future<void> _attempt(Future<void> Function() refresh) async {
    try {
      await refresh();
    } on ForkApiException catch (e) {
      LogService.instance.warning('ImportFollower', 'Could not refresh after an import: $e');
    }
  }
}
