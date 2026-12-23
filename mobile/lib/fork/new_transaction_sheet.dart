import 'package:flutter/material.dart';

import '../models/account.dart';
import '../screens/transaction_form_screen.dart';
import '../widgets/sure_button.dart';
import 'bank_sync_scope.dart';
import 'form_sheet.dart';
import 'strings/transfer_strings.dart';
import 'transfer_form_screen.dart';

enum _Outcome { wantsTransfer }

/// Asks for a new transaction of [account], or a transfer that starts there.
/// Completes with true when a transaction was created. A transfer brings the
/// lists and balances up to date itself.
Future<bool> showNewTransactionSheet(BuildContext context, Account account) async {
  final outcome = await showFormSheet<Object>(
    context,
    hasSurface: false,
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SureButton(
          label: TransferStrings.of(context).transferInstead,
          variant: SureButtonVariant.secondary,
          leading: const Icon(Icons.swap_horiz, size: 18),
          onPressed: () => Navigator.of(context).maybePop(_Outcome.wantsTransfer),
        ),
        const SizedBox(height: 8),
        Flexible(child: TransactionFormScreen(account: account)),
      ],
    ),
  );
  if (outcome != _Outcome.wantsTransfer) return outcome == true;
  if (!context.mounted) return false;

  await Navigator.of(context).push(
    BankSyncScope.route<void>(context, (_) => TransferFormScreen(fromAccountId: account.id)),
  );
  return false;
}
