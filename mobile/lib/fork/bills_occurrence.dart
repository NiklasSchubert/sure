enum BillState { upcoming, due, partial, overdue, paused, paid, skipped, missed }

/// One due date of a bill.
class BillOccurrence {
  final String id;
  final String recurringTransactionId;
  final String name;
  final DateTime dueOn;

  /// The snoozed date, or [dueOn] when it is not snoozed.
  final DateTime effectiveDueOn;
  final BillState state;
  final String currency;

  /// How many of the cents below make one unit of [currency], by the server's
  /// currency table. Intl's own table differs, for example for HUF.
  final int centsPerUnit;
  final int expectedCents;
  final int paidCents;
  final int remainingCents;

  /// Whether the amount is this due date's own instead of the bill's.
  final bool amountOverridden;
  final bool autopay;
  final Uri? paymentUrl;
  final bool canChange;
  final String? accountName;
  final String? merchantName;

  const BillOccurrence({
    required this.id,
    required this.recurringTransactionId,
    required this.name,
    required this.dueOn,
    required this.effectiveDueOn,
    required this.state,
    required this.currency,
    required this.centsPerUnit,
    required this.expectedCents,
    required this.paidCents,
    required this.remainingCents,
    required this.amountOverridden,
    required this.autopay,
    required this.paymentUrl,
    required this.canChange,
    required this.accountName,
    required this.merchantName,
  });

  /// Null for a row without an id or date, which nothing could be done with, or
  /// without the factor of its amounts, which would show wrong ones.
  static BillOccurrence? tryParse(Map<String, dynamic> json) {
    final id = json['id']?.toString();
    final dueOn = DateTime.tryParse(json['due_on']?.toString() ?? '');
    final centsPerUnit = _cents(json['minor_unit_conversion']);
    if (id == null || dueOn == null || centsPerUnit < 1) return null;

    return BillOccurrence(
      id: id,
      recurringTransactionId: json['recurring_transaction_id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      dueOn: dueOn,
      effectiveDueOn: DateTime.tryParse(json['effective_due_on']?.toString() ?? '') ?? dueOn,
      state: BillState.values.asNameMap()[json['state']] ?? BillState.upcoming,
      currency: json['currency']?.toString() ?? '',
      centsPerUnit: centsPerUnit,
      expectedCents: _cents(json['expected_amount_cents']),
      paidCents: _cents(json['paid_amount_cents']),
      remainingCents: _cents(json['remaining_amount_cents']),
      amountOverridden: json['amount_overridden'] == true,
      autopay: json['autopay'] == true,
      paymentUrl: _webUri(json['payment_url']),
      canChange: json['can_change'] == true,
      accountName: _nameOf(json['account']),
      merchantName: _nameOf(json['merchant']),
    );
  }

  bool get isClosed => const {BillState.paid, BillState.skipped, BillState.missed}.contains(state);

  bool get isSnoozed => effectiveDueOn.isAfter(dueOn);

  bool get isPartiallyPaid => !isClosed && paidCents > 0;

  static int _cents(Object? cents) => cents is num ? cents.toInt() : 0;

  static String? _nameOf(Object? owner) => owner is Map ? owner['name']?.toString() : null;

  static Uri? _webUri(Object? url) {
    final uri = Uri.tryParse(url?.toString() ?? '');
    final isWebLink = uri != null && uri.host.isNotEmpty && const {'http', 'https'}.contains(uri.scheme);
    return isWebLink ? uri : null;
  }
}

typedef BillTotal = ({int cents, int centsPerUnit});

/// The sections of the web's Bills overview.
class BillsOverview {
  final List<BillOccurrence> overdue;
  final List<BillOccurrence> thisMonth;

  /// Only the next due date of each bill.
  final List<BillOccurrence> later;
  final List<BillOccurrence> paidThisMonth;
  final List<BillOccurrence> skippedThisMonth;
  final List<BillOccurrence> paused;
  final Map<String, BillTotal> leftThisMonthByCurrency;

  const BillsOverview._({
    required this.overdue,
    required this.thisMonth,
    required this.later,
    required this.paidThisMonth,
    required this.skippedThisMonth,
    required this.paused,
    required this.leftThisMonthByCurrency,
  });

  factory BillsOverview.from(Iterable<BillOccurrence> occurrences, DateTime now) {
    final monthStart = DateTime(now.year, now.month);
    final nextMonthStart = DateTime(now.year, now.month + 1);
    final sorted = [...occurrences]..sort((a, b) => a.effectiveDueOn.compareTo(b.effectiveDueOn));

    bool isUntilMonthEnd(BillOccurrence bill) => bill.effectiveDueOn.isBefore(nextMonthStart);
    bool isInMonth(BillOccurrence bill) =>
        isUntilMonthEnd(bill) && !bill.effectiveDueOn.isBefore(monthStart);
    List<BillOccurrence> inState(BillState state) =>
        sorted.where((bill) => bill.state == state).toList();

    final overdue = inState(BillState.overdue);
    final upcoming = sorted.where(
      (bill) => const {BillState.upcoming, BillState.due, BillState.partial}.contains(bill.state),
    );
    final thisMonth = upcoming.where(isUntilMonthEnd).toList();

    final nextBySeries = <String, BillOccurrence>{};
    for (final bill in upcoming.where((bill) => !isUntilMonthEnd(bill))) {
      nextBySeries.putIfAbsent(bill.recurringTransactionId, () => bill);
    }

    final leftByCurrency = <String, BillTotal>{};
    for (final bill in [...overdue, ...thisMonth].where((bill) => bill.remainingCents > 0)) {
      leftByCurrency.update(
        bill.currency,
        (sum) => (cents: sum.cents + bill.remainingCents, centsPerUnit: sum.centsPerUnit),
        ifAbsent: () => (cents: bill.remainingCents, centsPerUnit: bill.centsPerUnit),
      );
    }

    return BillsOverview._(
      overdue: overdue,
      thisMonth: thisMonth,
      later: nextBySeries.values.toList(),
      paidThisMonth: inState(BillState.paid).where(isInMonth).toList(),
      skippedThisMonth: inState(BillState.skipped).where(isInMonth).toList(),
      paused: inState(BillState.paused),
      leftThisMonthByCurrency: leftByCurrency,
    );
  }

  bool get isEmpty => [overdue, thisMonth, later, paidThisMonth, skippedThisMonth, paused]
      .every((section) => section.isEmpty);
}
