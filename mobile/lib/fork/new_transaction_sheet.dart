import 'package:flutter/material.dart';

import '../models/account.dart';
import '../services/preferences_service.dart';
import 'bank_sync_scope.dart';
import 'form_sheet.dart';
import 'new_transaction_form.dart';
import 'transaction_draft.dart';
import 'transfer_form_screen.dart';

enum _Outcome { wantsTransfer }

/// Asks for a new transaction of [account] that starts out like [template].
/// Completes with true when it was created.
Future<bool> showDuplicateTransactionSheet(
  BuildContext context,
  Account account,
  TransactionTemplate template,
) async {
  final isCreated = await showFormSheet<bool>(
    context,
    hasSurface: false,
    builder: (_) => NewTransactionForm(account: account, template: template),
  );
  return isCreated ?? false;
}

/// Asks for a new transaction of [account], or a transfer that starts there.
/// Completes with true when a transaction was created. A transfer brings the
/// lists and balances up to date itself.
Future<bool> showNewTransactionSheet(BuildContext context, Account account) async {
  final isGuided = await PreferencesService.instance.getGuidesNewTransactions();
  if (!context.mounted) return false;

  final outcome = await showFormSheet<Object>(
    context,
    hasSurface: false,
    builder: (context) => NewTransactionForm(
      account: account,
      isGuided: isGuided,
      onTransfer: () => Navigator.of(context).maybePop(_Outcome.wantsTransfer),
    ),
  );
  if (outcome != _Outcome.wantsTransfer) return outcome == true;
  if (!context.mounted) return false;

  await Navigator.of(context).push(
    BankSyncScope.route<void>(context, (_) => TransferFormScreen(fromAccountId: account.id)),
  );
  return false;
}
