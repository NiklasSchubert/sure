import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/recurring_series.dart';

void main() {
  final now = DateTime(2026, 12, 1, 9);

  RecurringSeries series(
    String id, {
    String? next = '2026-12-10',
    String status = 'active',
    int cents = 1000,
    String currency = 'EUR',
    String billType = 'bill',
  }) {
    return RecurringSeries.fromJson({
      'id': id,
      'name': id,
      'amount': '€10.00',
      'amount_cents': cents,
      'currency': currency,
      'next_expected_date': next,
      'status': status,
      'bill_type': billType,
    });
  }

  test('reads the API fields', () {
    final parsed = RecurringSeries.fromJson({
      'id': 'r1',
      'name': 'NETFLIX.COM',
      'amount': '€12.99',
      'amount_cents': 1299,
      'currency': 'EUR',
      'next_expected_date': '2026-12-05',
      'status': 'active',
      'bill_type': 'subscription',
      'autopay': true,
      'account': {'id': 'a1', 'name': 'Checking'},
      'merchant': {'id': 'm1', 'name': 'Netflix'},
    });

    expect(parsed.displayName, 'NETFLIX.COM');
    expect(parsed.accountName, 'Checking');
    expect(parsed.autopay, isTrue);
    expect(parsed.amountCents, 1299);
    expect(parsed.nextExpectedDate, DateTime(2026, 12, 5));
    expect(parsed.isIncome, isFalse);
  });

  test('a detected series without a name goes by its merchant', () {
    final parsed = RecurringSeries.fromJson({
      'id': 'r1',
      'name': null,
      'merchant': {'id': 'm1', 'name': 'Netflix'},
    });
    expect(parsed.displayName, 'Netflix');
  });

  test('income is recognised by bill type or a negative amount', () {
    expect(series('a', billType: 'income', cents: -300000).isIncome, isTrue);
    expect(series('b', billType: 'bill', cents: -500).isIncome, isTrue);
    expect(series('c').isIncome, isFalse);
  });

  test('sorts active series into overdue, next seven days and later', () {
    final overview = RecurringOverview.from([
      series('later', next: '2026-12-20'),
      series('soon-end', next: '2026-12-08'),
      series('today', next: '2026-12-01'),
      series('overdue', next: '2026-11-28'),
      series('undated', next: null),
    ], now);

    expect(overview.overdue.map((s) => s.id), ['overdue']);
    expect(overview.nextSevenDays.map((s) => s.id), ['today', 'soon-end']);
    expect(overview.later.map((s) => s.id), ['later', 'undated']);
  });

  test('keeps paused and inactive apart and hides suggested and ended', () {
    final overview = RecurringOverview.from([
      series('paused', status: 'paused'),
      series('inactive', status: 'inactive'),
      series('suggested', status: 'suggested'),
      series('ended', status: 'ended'),
    ], now);

    expect(overview.dormant.map((s) => s.id), ['inactive', 'paused']);
    expect(overview.overdue, isEmpty);
    expect(overview.nextSevenDays, isEmpty);
    expect(overview.later, isEmpty);
  });

  test('sums what is due within 30 days per currency, without income', () {
    final overview = RecurringOverview.from([
      series('rent', next: '2026-12-03', cents: 80000),
      series('overdue', next: '2026-11-30', cents: 500),
      series('gym', next: '2026-12-31', cents: 3000),
      series('too-late', next: '2027-01-01', cents: 9999),
      series('salary', next: '2026-12-20', cents: -300000, billType: 'income'),
      series('usd', next: '2026-12-15', cents: 1000, currency: 'USD'),
      series('paused', status: 'paused', cents: 7000),
    ], now);

    expect(overview.dueNext30DaysCentsByCurrency, {'EUR': 83500, 'USD': 1000});
  });
}
