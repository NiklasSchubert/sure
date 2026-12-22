import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/bills_occurrence.dart';

import '../support/bills_fixtures.dart';

void main() {
  List<BillOccurrence> parse(List<Map<String, dynamic>> rows) =>
      rows.map(BillOccurrence.tryParse).whereType<BillOccurrence>().toList();
  List<String> ids(List<BillOccurrence> bills) => bills.map((bill) => bill.id).toList();

  BillsOverview overviewOf(List<Map<String, dynamic>> rows) =>
      BillsOverview.from(parse(rows), DateTime(2026, 6, 15, 18));

  test('sorts bills into the sections of the web', () {
    final overview = overviewOf([
      billJson('month-end', due: '2026-06-30', state: 'upcoming'),
      billJson('due', due: '2026-06-14', state: 'due'),
      billJson('late', due: '2026-06-01', state: 'overdue'),
      billJson('snoozed-out', due: '2026-06-10', snoozedUntil: '2026-07-01', state: 'upcoming'),
      billJson('paid', due: '2026-06-02', state: 'paid', paid: 8000),
      billJson('skipped', due: '2026-06-03', state: 'skipped'),
      billJson('paused', due: '2026-05-03', state: 'paused'),
    ]);

    expect(ids(overview.overdue), ['late']);
    expect(ids(overview.thisMonth), ['due', 'month-end']);
    expect(ids(overview.later), ['snoozed-out']);
    expect(ids(overview.paidThisMonth), ['paid']);
    expect(ids(overview.skippedThisMonth), ['skipped']);
    expect(ids(overview.paused), ['paused']);
  });

  test('lists only the next due date of a bill after this month', () {
    final overview = overviewOf([
      billJson('august', series: 's1', due: '2026-08-16', state: 'upcoming'),
      billJson('july', series: 's1', due: '2026-07-16', state: 'upcoming'),
      billJson('other', series: 's2', due: '2026-07-20', state: 'upcoming'),
    ]);

    expect(ids(overview.later), ['july', 'other']);
  });

  test('leaves out bills settled for another month', () {
    final overview = overviewOf([
      billJson('next-month', due: '2026-07-01', state: 'paid', paid: 8000),
      billJson('last-month', due: '2026-05-31', state: 'skipped'),
    ]);

    expect(overview.isEmpty, isTrue);
  });

  test('sums what is left of overdue bills and this month per currency', () {
    final overview = overviewOf([
      billJson('late', due: '2026-06-01', state: 'overdue', expected: 1000),
      billJson('partial', state: 'partial', expected: 5000, paid: 2000),
      billJson('dollars', currency: 'USD', expected: 700),
      billJson('later', due: '2026-07-16', state: 'upcoming', expected: 90000),
      billJson('paid', state: 'paid', expected: 400, paid: 400),
      billJson('paused', due: '2026-06-01', state: 'paused', expected: 300),
    ]);

    expect(overview.leftThisMonthByCurrency, {
      'EUR': (cents: 4000, centsPerUnit: 100),
      'USD': (cents: 700, centsPerUnit: 100),
    });
  });

  test('takes only web addresses as payment link', () {
    Uri? linkOf(String? url) => parse([billJson('b1', paymentUrl: url)]).single.paymentUrl;

    expect(linkOf('https://pay.example.com/1'), Uri.parse('https://pay.example.com/1'));
    expect(linkOf('javascript:alert(1)'), isNull);
    expect(linkOf('https://'), isNull);
    expect(linkOf(null), isNull);
  });

  test('skips rows without an id, a date or the factor of their amounts', () {
    for (final key in ['id', 'due_on', 'minor_unit_conversion']) {
      expect(parse([billJson('b1')..remove(key)]), isEmpty, reason: key);
    }
  });
}
