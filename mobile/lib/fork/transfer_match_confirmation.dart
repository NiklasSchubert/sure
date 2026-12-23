import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/transaction.dart';
import '../providers/accounts_provider.dart';
import 'decimal_text.dart';
import 'minor_units.dart';
import 'strings/transfer_strings.dart';
import 'transaction_figures.dart';
import 'transfer_match_service.dart';
import 'transfer_side_tile.dart';

/// Asks before [transaction] is linked with [candidate].
Future<bool> confirmMatch(
  BuildContext context, {
  required Transaction transaction,
  required TransferCandidate candidate,
}) {
  final strings = TransferStrings.of(context);
  return _confirm(
    context,
    title: strings.matchQuestion,
    confirm: strings.matchTransfer,
    transaction: transaction,
    counterpart: (label) => TransferSideTile(
      label: label,
      accountName: candidate.accountName,
      name: candidate.name,
      isoDate: candidate.date,
      amount: formatMinorUnits(-candidate.amountCents, candidate.currency),
    ),
    consequences: [strings.matchExplanation],
  );
}

/// Asks before the other side of [transaction] is booked in [account].
Future<bool> confirmBooking(
  BuildContext context, {
  required Transaction transaction,
  required TransferTargetAccount account,
}) {
  final strings = TransferStrings.of(context);
  final ownAccount = _accountNameOf(context, transaction);
  final accountCurrency = account.currency;
  final isConverted = accountCurrency != null && accountCurrency != transaction.currency;

  return _confirm(
    context,
    title: strings.bookQuestion,
    confirm: strings.book,
    transaction: transaction,
    counterpart: (label) => TransferSideTile(
      label: label,
      accountName: account.name,
      // How the server names it, in every language
      name: 'Transfer to ${transaction.isIncome ? ownAccount : account.name}',
      isoDate: transaction.date,
      amount: _signedAmount(transaction, isIncome: !transaction.isIncome),
    ),
    consequences: [
      strings.bookExplanation(account.name),
      if (isConverted) strings.bookedInCurrency(transaction.currency, accountCurrency),
    ],
  );
}

String _accountNameOf(BuildContext context, Transaction transaction) {
  final accounts = context.read<AccountsProvider?>()?.accounts ?? const [];
  final account = accounts.where((account) => account.id == transaction.accountId).firstOrNull;
  return account?.name ?? TransferStrings.of(context).thisAccount;
}

String _signedAmount(Transaction transaction, {required bool isIncome}) {
  final exact = exactAmountOf(transaction);
  if (exact == null) return shownAmountOf(transaction);
  return formatDecimalMoney(isIncome ? exact : '-$exact', transaction.currency);
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String confirm,
  required Transaction transaction,
  required Widget Function(String label) counterpart,
  required List<String> consequences,
}) async {
  final strings = TransferStrings.of(context);
  final isIncome = transaction.isIncome;
  final ownSide = TransferSideTile(
    label: isIncome ? strings.to : strings.from,
    accountName: _accountNameOf(context, transaction),
    name: transaction.name,
    isoDate: transaction.date,
    amount: _signedAmount(transaction, isIncome: isIncome),
  );
  final otherSide = counterpart(isIncome ? strings.from : strings.to);

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            ...isIncome ? [otherSide, ownSide] : [ownSide, otherSide],
            for (final consequence in consequences) Text(consequence),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(AppLocalizations.of(context).commonCancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return confirmed == true;
}
