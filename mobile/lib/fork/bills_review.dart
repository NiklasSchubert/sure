import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_tokens.dart';
import '../utils/money_masker.dart';
import 'bills_occurrence.dart';
import 'bills_occurrence_sheet.dart';
import 'bills_suggestion.dart';
import 'busy.dart';
import 'device_locale.dart';
import 'minor_units.dart';
import 'strings/bills_strings.dart';
import 'strings/recurring_strings.dart';

/// The answer to the match or suggestion with [id].
typedef BillDecision = ({String id, bool confirms});

/// Asks about a transaction the server takes for the payment of a bill.
class PaymentMatchCard extends StatelessWidget {
  final SuggestedMatch match;
  final bool changesEnabled;

  /// The decision being saved.
  final BillDecision? deciding;
  final VoidCallback onConfirm;
  final VoidCallback onReject;

  const PaymentMatchCard({
    super.key,
    required this.match,
    required this.changesEnabled,
    this.deciding,
    required this.onConfirm,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final (:bill, :payment) = match;

    String mask(String amount) => MoneyMasker.mask(amount, hidden: hideAmounts);
    final amount =
        mask(formatMinorUnits(payment.cents, bill.currency, perUnit: bill.centsPerUnit));
    final details = billPaymentDetails(payment, strings, bill: bill, mask: mask);

    return _ReviewCard(
      title: strings.isPaymentFor(bill.name),
      subtitle: billPaymentName(payment, strings),
      details: '$amount · $details',
      confirmLabel: strings.linkPayment,
      rejectLabel: strings.notThisOne,
      onConfirm: changesEnabled ? onConfirm : null,
      onReject: changesEnabled ? onReject : null,
      isConfirming: deciding == (id: payment.id, confirms: true),
      isRejecting: deciding == (id: payment.id, confirms: false),
    );
  }
}

/// Asks about a bill or an income detected in the transactions.
class BillSuggestionCard extends StatelessWidget {
  final BillSuggestion suggestion;
  final bool changesEnabled;

  /// The decision being saved.
  final BillDecision? deciding;
  final VoidCallback onConfirm;
  final VoidCallback onDismiss;

  const BillSuggestionCard({
    super.key,
    required this.suggestion,
    required this.changesEnabled,
    this.deciding,
    required this.onConfirm,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final canDecide = changesEnabled && suggestion.canChange;
    final schedule = suggestion.schedule;
    final nextDate = suggestion.nextDate;
    final amount = formatMinorUnits(
      suggestion.cents,
      suggestion.currency,
      perUnit: suggestion.centsPerUnit,
    );

    return _ReviewCard(
      title: suggestion.name,
      subtitle: suggestion.accountName,
      details: [
        MoneyMasker.mask(amount, hidden: hideAmounts),
        if (schedule != null) RecurringStrings.of(context).scheduleText(schedule),
        strings.seenTimes(suggestion.seenCount),
        if (nextDate != null) strings.nextOn(DateFormat.yMMMd(deviceLocale).format(nextDate)),
        if (!suggestion.canChange) strings.readOnly,
      ].join(' · '),
      confirmLabel: suggestion.isIncome ? strings.addIncome : strings.addBill,
      rejectLabel: suggestion.isIncome ? strings.notIncome : strings.notABill,
      onConfirm: canDecide ? onConfirm : null,
      onReject: canDecide ? onDismiss : null,
      isConfirming: deciding == (id: suggestion.id, confirms: true),
      isRejecting: deciding == (id: suggestion.id, confirms: false),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String details;
  final String confirmLabel;
  final String rejectLabel;
  final VoidCallback? onConfirm;
  final VoidCallback? onReject;
  final bool isConfirming;
  final bool isRejecting;

  const _ReviewCard({
    required this.title,
    required this.subtitle,
    required this.details,
    required this.confirmLabel,
    required this.rejectLabel,
    required this.onConfirm,
    required this.onReject,
    required this.isConfirming,
    required this.isRejecting,
  });

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    final subtitle = this.subtitle;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      decoration: BoxDecoration(
        color: palette.surfaceInset,
        borderRadius: BorderRadius.circular(SureTokens.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          if (subtitle != null) Text(subtitle),
          Text(details, style: TextStyle(color: palette.textSecondary)),
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              TextButton(
                onPressed: onReject,
                child: BusyLabel(rejectLabel, isBusy: isRejecting),
              ),
              TextButton(
                onPressed: onConfirm,
                child: BusyLabel(confirmLabel, isBusy: isConfirming),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
