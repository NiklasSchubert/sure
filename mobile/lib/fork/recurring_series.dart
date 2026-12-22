import 'recurring_schedule.dart';

class RecurringSeries {
  static const _dormantStatuses = {'paused', 'inactive'};

  final String id;
  final String name;
  final String amountText;
  // Sure's sign convention: positive is money going out, income is negative
  final int? amountCents;
  final String currency;
  final DateTime? nextExpectedDate;
  final String status;
  final String? billType;
  final bool autopay;
  final String? accountName;
  final String? merchantName;
  final RecurringSchedule? schedule;

  const RecurringSeries({
    required this.id,
    required this.name,
    required this.amountText,
    required this.amountCents,
    required this.currency,
    required this.nextExpectedDate,
    required this.status,
    this.billType,
    this.autopay = false,
    this.accountName,
    this.merchantName,
    this.schedule,
  });

  factory RecurringSeries.fromJson(Map<String, dynamic> json) {
    final account = json['account'];
    final merchant = json['merchant'];
    final cents = json['amount_cents'];
    final nextDate = json['next_expected_date']?.toString();

    return RecurringSeries(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      amountText: json['amount']?.toString() ?? '',
      amountCents: cents is num ? cents.toInt() : null,
      currency: json['currency']?.toString() ?? '',
      nextExpectedDate: nextDate == null ? null : DateTime.tryParse(nextDate),
      status: json['status']?.toString() ?? '',
      billType: json['bill_type']?.toString(),
      autopay: json['autopay'] == true,
      accountName: account is Map ? account['name']?.toString() : null,
      merchantName: merchant is Map ? merchant['name']?.toString() : null,
      schedule: RecurringSchedule.fromSeries(json),
    );
  }

  /// A detected series carries only a merchant until someone names it.
  String get displayName => name.isEmpty ? merchantName ?? '' : name;

  bool get isIncome => billType == 'income' || (amountCents ?? 0) < 0;

  bool get isActive => status == 'active';

  bool get isDormant => _dormantStatuses.contains(status);
}

class RecurringOverview {
  static const _soonDays = 7;
  static const _dueWindowDays = 30;

  final List<RecurringSeries> overdue;
  final List<RecurringSeries> nextSevenDays;
  final List<RecurringSeries> later;
  final List<RecurringSeries> dormant;
  final Map<String, int> dueNext30DaysCentsByCurrency;

  const RecurringOverview._({
    required this.overdue,
    required this.nextSevenDays,
    required this.later,
    required this.dormant,
    required this.dueNext30DaysCentsByCurrency,
  });

  factory RecurringOverview.from(List<RecurringSeries> series, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final soonEnd = today.add(const Duration(days: _soonDays));
    final dueWindowEnd = today.add(const Duration(days: _dueWindowDays));

    final active = series.where((s) => s.isActive).toList()
      ..sort(_byNextDate);
    final dormant = series.where((s) => s.isDormant).toList()
      ..sort((a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));

    final overdue = <RecurringSeries>[];
    final nextSevenDays = <RecurringSeries>[];
    final later = <RecurringSeries>[];
    final dueByCurrency = <String, int>{};

    for (final s in active) {
      final next = s.nextExpectedDate;
      if (next == null) {
        later.add(s);
        continue;
      }

      final nextDay = DateTime(next.year, next.month, next.day);
      if (nextDay.isBefore(today)) {
        overdue.add(s);
      } else if (!nextDay.isAfter(soonEnd)) {
        nextSevenDays.add(s);
      } else {
        later.add(s);
      }

      final cents = s.amountCents;
      final isDueSoon = !nextDay.isAfter(dueWindowEnd);
      if (cents != null && isDueSoon && !s.isIncome) {
        dueByCurrency.update(s.currency, (sum) => sum + cents, ifAbsent: () => cents);
      }
    }

    return RecurringOverview._(
      overdue: overdue,
      nextSevenDays: nextSevenDays,
      later: later,
      dormant: dormant,
      dueNext30DaysCentsByCurrency: dueByCurrency,
    );
  }

  static int _byNextDate(RecurringSeries a, RecurringSeries b) {
    final aDate = a.nextExpectedDate;
    final bDate = b.nextExpectedDate;
    if (aDate == null && bDate == null) return 0;
    if (aDate == null) return 1;
    if (bDate == null) return -1;
    return aDate.compareTo(bDate);
  }
}
