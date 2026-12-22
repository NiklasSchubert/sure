import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'bills_amount.dart';
import 'bills_occurrence.dart';
import 'device_locale.dart';
import 'strings/bills_strings.dart';

enum BillAction { pay, markPaid, skip, snooze, changeAmount, reopen }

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
Future<BillAction?> showBillSheet(
  BuildContext context, {
  required BillOccurrence bill,
  required DateTime now,
  required bool changesEnabled,
}) {
  return showModalBottomSheet<BillAction>(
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

    String amount(int cents) => MoneyMasker.mask(
          formatBillAmount(cents, bill.currency, centsPerUnit: bill.centsPerUnit),
          hidden: hideAmounts,
        );

    VoidCallback? choose(BillAction action) =>
        changesEnabled ? () => Navigator.of(context).pop(action) : null;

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
            const SizedBox(height: 16),
            if (bill.paymentUrl != null && !bill.isClosed)
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pop(BillAction.pay),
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
              Wrap(
                spacing: 8,
                children: [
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
