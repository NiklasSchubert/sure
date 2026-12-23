import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/offline_transaction.dart';
import '../providers/auth_provider.dart';
import '../providers/transaction_splits_provider.dart';
import '../providers/transactions_provider.dart';
import 'account_recalculation.dart';
import 'session.dart';
import 'transaction_cache_prune.dart';

/// Split parents and children can't be deleted like plain transactions: the
/// server refuses a child, and deleting a parent cascades to its children.
/// Returns true, after telling the user why, when any of [transactions] must
/// not be deleted.
///
/// Rows the index flags as split parents or children are blocked straight
/// away, even offline. Every other row is looked up, and a lookup that fails
/// while online blocks the delete.
Future<bool> blockSplitDeletes(
  BuildContext context,
  List<OfflineTransaction> transactions, {
  bool fresh = false,
}) async {
  if (transactions.isEmpty) return false;
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final splits = context.read<TransactionSplitsProvider>();
  final auth = context.read<AuthProvider>();
  final token = splits.isOnline ? await auth.getValidAccessToken() : null;

  final statuses = await Future.wait(
    transactions.map((transaction) {
      final flaggedSplit =
          transaction.splitParent == true || transaction.splitChild == true;
      if (flaggedSplit) {
        return Future.value(SplitDeleteStatus.split);
      }
      return splits.checkBeforeDelete(
        accessToken: token,
        transactionId: transaction.id!,
        fresh: fresh,
      );
    }),
  );

  final anySplit = statuses.contains(SplitDeleteStatus.split);
  final anyUnknown = statuses.contains(SplitDeleteStatus.unknown);
  if (!anySplit && !anyUnknown) return false;

  final reason = anySplit
      ? l.transactionsListSplitDeleteBlocked
      : l.transactionsListSplitStatusUnknown;
  messenger.showSnackBar(SnackBar(content: Text(reason)));
  return true;
}

/// Asks first, then deletes one synced transaction.
Future<bool> confirmAndDeleteTransaction(
  BuildContext context,
  OfflineTransaction transaction,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final auth = context.read<AuthProvider>();
  final transactionsProvider = context.read<TransactionsProvider>();
  final publishDeletion = _afterDeletionOf(context, [transaction]);

  final confirmed = await _confirm(
    context,
    title: l.transactionsListDeleteTitle,
    content: l.transactionsListDeleteSingleContent(transaction.name),
    action: l.commonDelete,
  );
  if (!confirmed || !context.mounted) return false;
  if (await blockSplitDeletes(context, [transaction], fresh: true)) {
    return false;
  }

  final token = await auth.getValidAccessToken();
  if (token == null) {
    messenger.showSnackBar(
      SnackBar(content: Text(l.transactionsListDeleteNoToken)),
    );
    return false;
  }

  final deleted = await transactionsProvider.deleteTransaction(
    accessToken: token,
    transactionId: transaction.id!,
  );
  if (deleted) publishDeletion(token);
  final message = deleted
      ? l.transactionsListDeletedSuccess
      : l.transactionsListSingleDeleteFailed;
  messenger.showSnackBar(SnackBar(content: Text(message)));
  return deleted;
}

/// Asks first, then deletes every synced transaction in [transactions].
Future<bool> confirmAndDeleteTransactions(
  BuildContext context,
  List<OfflineTransaction> transactions,
) async {
  if (transactions.isEmpty) return false;
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final auth = context.read<AuthProvider>();
  final transactionsProvider = context.read<TransactionsProvider>();
  final publishDeletion = _afterDeletionOf(context, transactions);

  final confirmed = await _confirm(
    context,
    title: l.transactionsListDeleteMultiTitle,
    content: l.transactionsListDeleteMultiContent,
    action: l.commonDelete,
  );
  if (!confirmed || !context.mounted) return false;
  if (await blockSplitDeletes(context, transactions)) return false;

  final token = await auth.getValidAccessToken();
  if (token == null) return false;

  final deleted = await transactionsProvider.deleteMultipleTransactions(
    accessToken: token,
    transactionIds: [for (final transaction in transactions) transaction.id!],
  );
  if (deleted) publishDeletion(token);
  final message = deleted
      ? l.transactionsListDeletedMulti(transactions.length)
      : l.transactionsListDeleteFailed;
  messenger.showSnackBar(SnackBar(content: Text(message)));
  return deleted;
}

/// Offline, a deletion waits for the next sync and changes no balance yet.
void Function(String accessToken) _afterDeletionOf(
  BuildContext context,
  List<OfflineTransaction> transactions,
) {
  final recalculations = AccountRecalculations.maybeOf(context);
  final splits = context.read<TransactionSplitsProvider>();
  final accountIds = {for (final transaction in transactions) transaction.accountId};
  final session = Session.current;
  return (accessToken) {
    if (session.isOver || !splits.isOnline) return;
    for (final transaction in transactions) {
      // Keeps an older answer from bringing it back
      rememberMerge(removedId: transaction.id!, survivor: null);
    }
    unawaited(recalculations?.recalculate(accessToken: accessToken, accountIds: accountIds));
  };
}

/// Drops a transaction that was created offline and not uploaded yet.
Future<void> confirmAndUndoPendingTransaction(
  BuildContext context,
  OfflineTransaction transaction,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final transactionsProvider = context.read<TransactionsProvider>();

  final confirmed = await _confirm(
    context,
    title: l.transactionsListUndoTitle,
    content: l.transactionsListUndoRemovePending,
    action: l.commonUndo,
  );
  if (!confirmed) return;

  final undone = await transactionsProvider.undoPendingTransaction(
    localId: transaction.localId,
    syncStatus: transaction.syncStatus,
  );
  final message = undone
      ? l.transactionsListUndoPendingRemoved
      : l.transactionsListUndoFailed;
  messenger.showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String content,
  required String action,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final l = AppLocalizations.of(context);
      return AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}
