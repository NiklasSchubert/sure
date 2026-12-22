import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'bills_amount.dart';
import 'bills_match_reasons.dart';
import 'bills_occurrence.dart';
import 'bills_payment.dart';
import 'device_locale.dart';
import 'strings/bills_strings.dart';

enum BillAction { pay, markPaid, skip, snooze, changeAmount, reopen, linkTransaction, recordPayment }

enum PaymentAction { unlink, confirmMatch, rejectMatch }

sealed class BillChoice {}

class BillActionChoice extends BillChoice {
  final BillAction action;

  BillActionChoice(this.action);
}

class PaymentActionChoice extends BillChoice {
  final PaymentAction action;
  final BillPayment payment;

  PaymentActionChoice(this.action, this.payment);
}

/// What paid the bill: the name of the transaction, if it may be told.
String billPaymentName(BillPayment payment, BillsStrings strings) {
  final transaction = payment.transaction;
  if (transaction != null) return transaction.name;
  return payment.isLinked ? strings.hiddenTransaction : strings.manualPayment;
}

/// When, from which account and, for a suggestion, why. Names the amount of the
/// transaction too when it is in another currency than the bill.
String billPaymentDetails(
  BillPayment payment,
  BillsStrings strings, {
  required BillOccurrence bill,
  required String Function(String amount) mask,
}) {
  final transaction = payment.transaction;
  final isForeign = transaction != null && transaction.currency != bill.currency;
  return [
    DateFormat.yMMMd(deviceLocale).format(payment.paidOn),
    if (transaction?.accountName case final accountName?) accountName,
    if (isForeign)
      mask(
        formatBillAmount(
          transaction.cents,
          transaction.currency,
          centsPerUnit: transaction.centsPerUnit,
        ),
      ),
    if (transaction != null && payment.isSuggested)
      ...matchReasonTexts(
        strings,
        reasons: payment.matchReasons,
        bill: bill,
        transaction: transaction,
        mask: mask,
      ),
  ].join(' · ');
}

/// When [bill] is due, in the words the list and the sheet share.
String billDueLabel(BillOccurrence bill, BillsStrings strings, DateTime now) {
  final due = bill.effectiveDueOn;
  final pattern = due.year == now.year ? DateFormat.MMMEd(deviceLocale) : DateFormat.yMMMEd(deviceLocale);
  final date = pattern.format(due);
  // UTC, as a day with a clock change is not 24 hours long
  final daysLate =
      DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(due.year, due.month, due.day)).inDays;

  if (bill.isClosed) return strings.wasDueOn(date);
  if (bill.state == BillState.overdue) return strings.overdueSince(daysLate, date);
  if (daysLate == 0) return strings.dueToday;
  if (bill.isSnoozed && daysLate < 0) return strings.snoozedUntil(date);
  return strings.dueOn(date);
}

/// Shows a bill and completes with what the user wants to do about it.
Future<BillChoice?> showBillSheet(
  BuildContext context, {
  required BillOccurrence bill,
  required DateTime now,
  required bool changesEnabled,
}) {
  return showModalBottomSheet<BillChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _BillSheet(bill: bill, now: now, changesEnabled: changesEnabled),
  );
}

class _BillSheet extends StatelessWidget {
  final BillOccurrence bill;
  final DateTime now;
  final bool changesEnabled;

  const _BillSheet({required this.bill, required this.now, required this.changesEnabled});

  String _headline(BillsStrings strings, String Function(int cents) amount) {
    return switch (bill.state) {
      BillState.paid => strings.paidHeadline(amount(bill.paidCents)),
      BillState.skipped => strings.skipped,
      _ => strings.remaining(amount(bill.remainingCents)),
    };
  }

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;
    final secondary = TextStyle(color: palette.textSecondary);
    final isOverdue = bill.state == BillState.overdue;
    final merchantName = bill.merchantName;
    final accountName = bill.accountName;

    final payments = bill.payments;

    String mask(String amount) => MoneyMasker.mask(amount, hidden: hideAmounts);
    String amount(int cents) =>
        mask(formatBillAmount(cents, bill.currency, centsPerUnit: bill.centsPerUnit));

    void close(BillChoice choice) {
      final isClosing = ModalRoute.of(context)?.isCurrent == false;
      if (!isClosing) Navigator.of(context).pop(choice);
    }

    VoidCallback? choose(BillAction action) =>
        changesEnabled ? () => close(BillActionChoice(action)) : null;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(bill.name, style: textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              billDueLabel(bill, strings, now),
              style: isOverdue ? TextStyle(color: palette.destructive) : secondary,
            ),
            const SizedBox(height: 16),
            Text(_headline(strings, amount), style: SureMoney.tabular(textTheme.headlineSmall)),
            Text(
              strings.paidOf(amount(bill.paidCents), amount(bill.expectedCents)),
              style: SureMoney.tabular(secondary),
            ),
            const SizedBox(height: 16),
            if (bill.isSnoozed)
              _Detail(label: strings.dueDate, text: DateFormat.yMMMEd(deviceLocale).format(bill.dueOn)),
            if (accountName != null) _Detail(label: strings.account, text: accountName),
            if (merchantName != null && merchantName != bill.name)
              _Detail(label: strings.merchant, text: merchantName),
            if (bill.state == BillState.paused) Text(strings.paused, style: secondary),
            if (bill.autopay) Text(strings.autopay, style: secondary),
            if (!bill.canChange) Text(strings.readOnly, style: secondary),
            if (payments != null && payments.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(strings.payments, style: textTheme.labelMedium?.merge(secondary)),
              for (final payment in payments)
                _PaymentRow(
                  name: billPaymentName(payment, strings),
                  details: billPaymentDetails(payment, strings, bill: bill, mask: mask),
                  amount: amount(payment.cents),
                  payment: payment,
                  canChange: payment.isSuggested ? bill.canReviewMatches : bill.canChange,
                  onChosen: changesEnabled
                      ? (action) => close(PaymentActionChoice(action, payment))
                      : null,
                ),
            ],
            const SizedBox(height: 16),
            if (bill.paymentUrl != null && !bill.isClosed)
              OutlinedButton.icon(
                onPressed: () => close(BillActionChoice(BillAction.pay)),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(strings.pay),
              ),
            if (bill.canChange && bill.isClosed)
              OutlinedButton(onPressed: choose(BillAction.reopen), child: Text(strings.reopen)),
            if (bill.canChange && !bill.isClosed) ...[
              FilledButton(onPressed: choose(BillAction.markPaid), child: Text(strings.markPaid)),
              const SizedBox(height: 4),
              Text(strings.markPaidHint, style: textTheme.bodySmall?.merge(secondary)),
              const SizedBox(height: 8),
              if (payments != null)
                OutlinedButton.icon(
                  onPressed: choose(BillAction.linkTransaction),
                  icon: const Icon(Icons.link, size: 18),
                  label: Text(strings.linkTransaction),
                ),
              Wrap(
                spacing: 8,
                children: [
                  if (payments != null)
                    TextButton(
                      onPressed: choose(BillAction.recordPayment),
                      child: Text(strings.recordPayment),
                    ),
                  TextButton(onPressed: choose(BillAction.snooze), child: Text(strings.snooze)),
                  TextButton(onPressed: choose(BillAction.changeAmount), child: Text(strings.changeAmount)),
                  TextButton(onPressed: choose(BillAction.skip), child: Text(strings.skip)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PaymentRow extends StatelessWidget {
  final String name;
  final String details;
  final String amount;
  final BillPayment payment;
  final bool canChange;

  /// Null while changes are not possible.
  final ValueChanged<PaymentAction>? onChosen;

  const _PaymentRow({
    required this.name,
    required this.details,
    required this.amount,
    required this.payment,
    required this.canChange,
    required this.onChosen,
  });

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final choose = onChosen;

    Widget button(PaymentAction action, String label) => TextButton(
          onPressed: choose == null ? null : () => choose(action),
          child: Text(label),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(payment.isSuggested ? '${strings.needsReview} · $details' : details),
          trailing: Text(
            amount,
            style: SureMoney.tabular(Theme.of(context).textTheme.titleSmall),
          ),
        ),
        if (canChange)
          Wrap(
            alignment: WrapAlignment.end,
            children: payment.isSuggested
                ? [
                    button(PaymentAction.rejectMatch, strings.notThisOne),
                    button(PaymentAction.confirmMatch, strings.linkPayment),
                  ]
                : [
                    button(
                      PaymentAction.unlink,
                      payment.isLinked
                          ? strings.unlink
                          : AppLocalizations.of(context).commonDelete,
                    ),
                  ],
          ),
      ],
    );
  }
}

class _Detail extends StatelessWidget {
  final String label;
  final String text;

  const _Detail({required this.label, required this.text});

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: palette.textSecondary)),
          const SizedBox(width: 16),
          Expanded(child: Text(text, textAlign: TextAlign.end)),
        ],
      ),
    );
  }
}
