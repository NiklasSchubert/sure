import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/offline_transaction.dart';
import '../models/transaction.dart';
import '../providers/auth_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/offline_storage_service.dart';
import '../services/transactions_service.dart';
import 'account_recalculation.dart';
import 'busy.dart';
import 'session.dart';
import 'snack_bars.dart';
import 'strings/failed_upload_strings.dart';

enum _FailedUploadChoice { retry, discard }

/// What a retry can leave out, by the server's words when it does not know it.
enum UploadLabel {
  category('Unknown category id'),
  merchant('Unknown merchant id'),
  tags('Unknown tag id');

  final String refusal;

  const UploadLabel(this.refusal);
}

// A row with a server id failed to be deleted, which the next sync undoes
bool isFailedUpload(OfflineTransaction transaction) =>
    transaction.hasFailed && transaction.id == null;

final _localIdsAtWork = <String>{};

/// Asks what to do with a transaction the server did not take, and does it.
/// [onWorkingChanged] tells when that begins and ends.
Future<void> resolveFailedUpload(
  BuildContext context,
  OfflineTransaction transaction, {
  ValueChanged<bool>? onWorkingChanged,
}) async {
  final localId = transaction.localId;
  if (!_localIdsAtWork.add(localId)) return;
  try {
    final strings = FailedUploadStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<AuthProvider>();
    final transactions = context.read<TransactionsProvider>();
    final recalculations = AccountRecalculations.maybeOf(context);
    final storage = OfflineStorageService();
    final session = Session.current;
    void say(String message) => messenger.showSnackBar(SnackBar(content: Text(message)));
    void complain(String message) => messenger.showError(message);

    final choice = await _askWhatToDo(context, transaction, strings);
    if (choice == null) return;

    await tellingWork(onWorkingChanged, () async {
      final accessToken = await auth.getValidAccessToken();
      if (accessToken == null) {
        complain(strings.signInAgain);
        return;
      }

      if (choice == _FailedUploadChoice.discard) {
        await storage.deleteTransaction(localId);
        say(strings.discarded);
      } else {
        final (:uploaded, :leftOut, :error) = await _upload(accessToken, transaction);
        if (session.isOver) return;
        if (uploaded == null) {
          complain(strings.failure(error));
          return;
        }
        await storage.updateTransactionSyncStatus(
          localId: localId,
          syncStatus: SyncStatus.synced,
          serverId: uploaded.id,
        );
        if (session.isOver) return;
        // Drops what was left out from the cached row as well
        await storage.upsertTransactionFromServer(uploaded, accountId: transaction.accountId);
        unawaited(
          recalculations?.recalculate(
            accessToken: accessToken,
            accountIds: {transaction.accountId},
          ),
        );
        say(strings.uploaded(leftOut));
      }
      if (session.isOver) return;
      await transactions.fetchTransactions(accessToken: accessToken);
    });
  } finally {
    _localIdsAtWork.remove(localId);
  }
}

/// Repeats the upload without each label the server refuses. The queue's own
/// idempotency key keeps one that did arrive from being created twice.
Future<({Transaction? uploaded, Set<UploadLabel> leftOut, String? error})> _upload(
  String accessToken,
  OfflineTransaction transaction,
) async {
  final service = TransactionsService();
  var leftOut = <UploadLabel>{};
  while (true) {
    final answer = await service.createTransaction(
      accessToken: accessToken,
      accountId: transaction.accountId,
      name: transaction.name,
      date: transaction.date,
      amount: transaction.amount,
      currency: transaction.currency,
      nature: transaction.nature,
      notes: transaction.notes,
      categoryId: leftOut.contains(UploadLabel.category) ? null : transaction.categoryId,
      merchantId: leftOut.contains(UploadLabel.merchant) ? null : transaction.merchantId,
      tagIds: leftOut.contains(UploadLabel.tags) ? null : transaction.tagIds,
      externalId: transaction.localId,
      source: TransactionsService.mobileIdempotencySource,
    );
    final uploaded = answer['transaction'];
    if (uploaded is Transaction) return (uploaded: uploaded, leftOut: leftOut, error: null);

    final error = answer['error']?.toString();
    final refused = UploadLabel.values
        .where((label) => !leftOut.contains(label) && (error ?? '').contains(label.refusal))
        .toSet();
    if (refused.isEmpty) return (uploaded: null, leftOut: leftOut, error: error);
    leftOut = {...leftOut, ...refused};
  }
}

Future<_FailedUploadChoice?> _askWhatToDo(
  BuildContext context,
  OfflineTransaction transaction,
  FailedUploadStrings strings,
) {
  return showDialog<_FailedUploadChoice>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(strings.title),
      content: Text(strings.explanation(transaction.name)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(AppLocalizations.of(context).commonCancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_FailedUploadChoice.discard),
          style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          child: Text(strings.discard),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_FailedUploadChoice.retry),
          child: Text(strings.tryAgain),
        ),
      ],
    ),
  );
}
