import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/accounts_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/log_service.dart';
import '../services/offline_storage_service.dart';
import 'account_recalculation.dart';
import 'category_change_publisher.dart';
import 'session.dart';
import 'transaction_cache_prune.dart';

/// Brings the rest of the app up to date after an account was created, changed
/// or deleted, also once the screen that did it is gone. Never throws: the
/// change itself is done.
class AccountChangePublisher {
  final AccountsProvider _accounts;
  final TransactionsProvider _transactions;
  final AccountRecalculations _recalculations;
  final OfflineStorageService _storage;
  final Session _session = Session.current;

  AccountChangePublisher({
    required AccountsProvider accounts,
    required TransactionsProvider transactions,
    required AccountRecalculations recalculations,
    OfflineStorageService? storage,
  })  : _accounts = accounts,
        _transactions = transactions,
        _recalculations = recalculations,
        _storage = storage ?? OfflineStorageService();

  factory AccountChangePublisher.of(BuildContext context) => AccountChangePublisher(
        accounts: context.read<AccountsProvider>(),
        transactions: context.read<TransactionsProvider>(),
        recalculations: AccountRecalculations.of(context),
      );

  /// Loads the accounts and the net worth again.
  Future<void> publish({required String accessToken}) async {
    if (_session.isOver) return;
    // Which transactions count can have changed, and with it the budgets
    categoryRevision.value++;
    // A load that began earlier would put the old accounts back
    await untilAccountsAreLoaded(_accounts);
    if (_session.isOver) return;
    await _accounts.fetchAccounts(accessToken: accessToken, forceSync: true);
  }

  /// The server still works out the balances of a new account.
  Future<void> publishCreation({required String accessToken, required String accountId}) async {
    await publish(accessToken: accessToken);
    if (_session.isOver) return;
    await _recalculations.recalculate(accessToken: accessToken, accountIds: {accountId});
  }

  /// Completes once nothing of the account is left on the phone.
  Future<void> publishDeletion({required String accessToken, required String accountId}) async {
    if (_session.isOver) return;
    await _forgetTransactions(accountId);
    if (_session.isOver) return;
    await _transactions.fetchTransactions(accessToken: accessToken);
    await publish(accessToken: accessToken);
  }

  Future<void> _forgetTransactions(String accountId) async {
    try {
      final cached = await _storage.getTransactions(accountId: accountId);
      // The server deletes them later, so until then a sync still brings them
      for (final transaction in cached) {
        final id = transaction.id;
        if (id != null) rememberMerge(removedId: id, survivor: null);
      }
      await _storage.deleteTransactions(cached.map((transaction) => transaction.localId));
    } catch (e) {
      LogService.instance.warning(
        'AccountChangePublisher',
        'Could not delete cached transactions: ${e.runtimeType}',
      );
    }
  }
}
