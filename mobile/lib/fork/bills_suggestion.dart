import 'bills_payment.dart';
import 'recurring_schedule.dart';

/// A bill or an income detected in the transactions, not reviewed yet.
class BillSuggestion {
  final String id;
  final String name;
  final bool isIncome;

  /// Without its sign.
  final int cents;
  final String currency;
  final int centsPerUnit;
  final int seenCount;
  final RecurringSchedule? schedule;
  final DateTime? nextDate;
  final String? accountName;
  final bool canChange;

  const BillSuggestion({
    required this.id,
    required this.name,
    required this.isIncome,
    required this.cents,
    required this.currency,
    required this.centsPerUnit,
    required this.seenCount,
    required this.schedule,
    required this.nextDate,
    required this.accountName,
    required this.canChange,
  });

  static BillSuggestion? tryParse(Map<String, dynamic> json) {
    final id = json['id']?.toString();
    final centsPerUnit = billInteger(json['minor_unit_conversion']);
    if (id == null || centsPerUnit < 1) return null;

    return BillSuggestion(
      id: id,
      name: json['display_name']?.toString() ?? '',
      isIncome: json['bill_type'] == 'income',
      cents: billInteger(json['amount_cents']).abs(),
      currency: json['currency']?.toString() ?? '',
      centsPerUnit: centsPerUnit,
      seenCount: billInteger(json['occurrence_count']),
      schedule: RecurringSchedule.fromSeries(json),
      nextDate: DateTime.tryParse(json['next_expected_date']?.toString() ?? ''),
      accountName: billOwnerName(json['account']),
      canChange: json['can_change'] == true,
    );
  }
}
