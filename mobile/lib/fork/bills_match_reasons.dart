import 'bills_amount.dart';
import 'bills_occurrence.dart';
import 'bills_payment.dart';
import 'strings/bills_strings.dart';

/// Why [transaction] may pay [bill], in the words of the web.
List<String> matchReasonTexts(
  BillsStrings strings, {
  required List<MatchReason> reasons,
  required BillOccurrence bill,
  required BillTransaction transaction,
  required String Function(String amount) mask,
}) {
  String dateText() {
    final paid = transaction.date;
    final due = bill.effectiveDueOn;
    // UTC, as a day with a clock change is not 24 hours long
    final daysAfterDue = DateTime.utc(paid.year, paid.month, paid.day)
        .difference(DateTime.utc(due.year, due.month, due.day))
        .inDays;
    if (daysAfterDue == 0) return strings.dueDateMatches;
    return daysAfterDue < 0
        ? strings.daysBeforeDue(-daysAfterDue)
        : strings.daysAfterDue(daysAfterDue);
  }

  String? amountText() {
    if (transaction.currency != bill.currency) return null;
    final difference = (transaction.cents - bill.expectedCents).abs();
    if (difference == 0) return strings.exactAmount;
    return strings.amountOff(
      mask(formatBillAmount(difference, bill.currency, centsPerUnit: bill.centsPerUnit)),
    );
  }

  return [
    for (final reason in reasons)
      switch (reason) {
        MatchReason.merchant => strings.sameMerchant,
        MatchReason.name => strings.nameMatches,
        MatchReason.transfer => strings.sameTransfer,
        MatchReason.reference => strings.referenceMatches,
        MatchReason.amount => amountText(),
        MatchReason.date => dateText(),
      },
  ].whereType<String>().toList();
}
