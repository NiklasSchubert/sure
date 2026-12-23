import 'dart:async';

import '../models/transaction.dart';
import '../providers/transactions_provider.dart';
import '../services/log_service.dart';
import '../services/offline_storage_service.dart';
import 'account_recalculation.dart';
import 'budget_widget_refresh.dart';
import 'category_change_publisher.dart';
import 'session.dart';
import 'transaction_cache_prune.dart';
import 'transaction_figures.dart';

typedef RefreshWidgets = Future<void> Function({
  required String accessToken,
  required DateTime changedMonth,
});

Future<void> _refreshBudgetWidgets({
  required String accessToken,
  required DateTime changedMonth,
}) =>
    refreshBudgetWidgetsAfterChange(
      shown: null,
      changedMonth: changedMonth,
      accessToken: () async => accessToken,
    );

/// Brings the rest of the app up to date once a transaction was edited.
class TransactionEditPublisher {
  final TransactionsProvider _transactionsProvider;
  final OfflineStorageService _storage;
  final RefreshWidgets _refreshWidgets;
  final AccountRecalculations? _recalculations;
  final Session _session = Session.current;

  TransactionEditPublisher({
    required TransactionsProvider transactionsProvider,
    OfflineStorageService? storage,
    RefreshWidgets refreshWidgets = _refreshBudgetWidgets,
    AccountRecalculations? recalculations,
  })  : _transactionsProvider = transactionsProvider,
        _storage = storage ?? OfflineStorageService(),
        _refreshWidgets = refreshWidgets,
        _recalculations = recalculations;

  /// Completes when the cache is up to date; what comes from the server
  /// follows. Never throws: the edit itself is saved. Pass
  /// [alwaysChangesBudgets] when [before] cannot tell.
  Future<void> publish({
    required String accessToken,
    required Transaction before,
    required Transaction saved,
    bool alwaysChangesBudgets = false,
  }) async {
    // Its answer took longer than signing out or deleting the transaction did
    if (_session.isOver || wasRemovedHere(saved.id)) return;

    rememberEdit(saved);
    try {
      await _storage.upsertTransactionFromServer(saved, accountId: before.accountId);
    } catch (e) {
      LogService.instance.warning(
        'TransactionEditPublisher',
        'Could not update the cached transaction: ${e.runtimeType}',
      );
    }

    if (_session.isOver) return;
    if (alwaysChangesBudgets || _changesBudgets(before, saved)) {
      refreshBudgets(accessToken: accessToken, changed: [before, saved]);
    }
    if (_changesBalance(before, saved)) {
      recalculate(accessToken: accessToken, accountId: before.accountId);
    }
    unawaited(_reload(accessToken));
  }

  void refreshBudgets({required String accessToken, required List<Transaction> changed}) {
    if (_session.isOver) return;
    categoryRevision.value++;
    unawaited(_refreshWidgets(accessToken: accessToken, changedMonth: _earliestDate(changed)));
  }

  void recalculate({required String accessToken, required String accountId}) {
    if (_session.isOver) return;
    unawaited(_recalculations?.recalculate(accessToken: accessToken, accountIds: {accountId}));
  }

  Future<void> _reload(String accessToken) async {
    await _transactionsProvider.fetchTransactions(accessToken: accessToken);
    if (_session.isOver) return;
    await _transactionsProvider.fetchTransactions(accessToken: accessToken, forceSync: true);
  }

  void syncInBackground({required String accessToken}) {
    if (_session.isOver) return;
    unawaited(_transactionsProvider.fetchTransactions(accessToken: accessToken, forceSync: true));
  }

  static bool _changesBalance(Transaction before, Transaction saved) =>
      before.date != saved.date ||
      before.nature != saved.nature ||
      exactAmountOf(before) != exactAmountOf(saved);

  static bool _changesBudgets(Transaction before, Transaction saved) =>
      before.categoryId != saved.categoryId || _changesBalance(before, saved);

  static DateTime _earliestDate(List<Transaction> transactions) {
    final dates = transactions.map((transaction) => DateTime.tryParse(transaction.date)).nonNulls;
    return dates.fold(DateTime.now(), (earliest, date) => date.isBefore(earliest) ? date : earliest);
  }
}
