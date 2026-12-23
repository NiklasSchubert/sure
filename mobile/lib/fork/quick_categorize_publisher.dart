import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models/category.dart' as models;
import '../providers/auth_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/database_helper.dart';
import 'bills_payment_publisher.dart';
import 'budget_widget_refresh.dart';
import 'category_change_publisher.dart';
import 'session.dart';
import 'transaction_cache_prune.dart';

/// Brings transactions, budgets and widgets up to date after a group got a
/// category or lost it again. Works on after its screen is gone.
///
/// Every change goes into the cache at once. The sync, which downloads all
/// transactions, waits until [close].
class QuickCategorizePublisher {
  final TransactionsProvider _transactions;
  final bool Function() _isSignedIn;
  final Future<void> Function(String accessToken) _sync;
  final Future<void> Function(String accessToken) _refreshWidgets;
  final DatabaseHelper? _database;

  /// Of the last change no sync has followed yet.
  String? _unsyncedToken;
  bool _isClosed = false;
  final Session _session = Session.current;

  QuickCategorizePublisher({
    required TransactionsProvider transactions,
    required bool Function() isSignedIn,
    required Future<void> Function(String accessToken) sync,
    required Future<void> Function(String accessToken) refreshWidgets,
    DatabaseHelper? database,
  })  : _transactions = transactions,
        _isSignedIn = isSignedIn,
        _sync = sync,
        _refreshWidgets = refreshWidgets,
        _database = database;

  factory QuickCategorizePublisher.of(BuildContext context) {
    final auth = context.read<AuthProvider>();
    return QuickCategorizePublisher(
      transactions: context.read<TransactionsProvider>(),
      isSignedIn: () => auth.isAuthenticated,
      sync: LinkedPaymentPublisher.of(context).publish,
      // The Budgets tab only does so while it shows the current month
      refreshWidgets: (accessToken) => refreshBudgetWidgetsAfterChange(
        shown: null,
        changedMonth: DateTime.now(),
        accessToken: () async => accessToken,
      ),
    );
  }

  /// [category] is null for transactions that lost theirs again.
  Future<void> publish({
    required String accessToken,
    required Set<String> transactionIds,
    required models.Category? category,
  }) async {
    if (transactionIds.isEmpty || _session.isOver) return;

    await cacheAssignedCategory(transactionIds, category, database: _database);
    // Signing out empties the cache, which must not fill up again
    if (_session.isOver || !_isSignedIn()) return;

    categoryRevision.value++;
    await _transactions.fetchTransactions(accessToken: accessToken);
    _unsyncedToken = accessToken;
    if (_isClosed) await _syncNow();
  }

  /// After a change whose answer got lost.
  Future<void> publishUnknown({required String accessToken}) async {
    _unsyncedToken = accessToken;
    await _syncNow();
  }

  /// Syncs what has changed. A change still being saved syncs when it is done.
  void close() {
    _isClosed = true;
    // Listeners rebuild, which they cannot while a screen is being disposed
    scheduleMicrotask(_syncNow);
  }

  Future<void> _syncNow() async {
    final accessToken = _unsyncedToken;
    _unsyncedToken = null;
    if (accessToken == null || _session.isOver || !_isSignedIn()) return;
    await Future.wait([_sync(accessToken), _refreshWidgets(accessToken)]);
  }
}
