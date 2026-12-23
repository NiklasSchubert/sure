import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sure_mobile/fork/budget_period_name.dart';

void main() {
  const german = Locale('de');

  setUpAll(() => initializeDateFormatting('de'));

  BudgetPeriodName period(String name, String start, String end) =>
      BudgetPeriodName.fromJson({'name': name, 'start_date': start, 'end_date': end});

  test('a calendar month is named after the month', () {
    final february = period('February 2028', '2028-02-01', '2028-02-29');

    expect(february.inLanguage(german), 'Februar 2028');
    expect(february.inLanguage(const Locale('en')), 'February 2028');
    expect(february.inLanguage(const Locale('sv')), 'February 2028');
  });

  test('a month that starts on another day names both ends', () {
    final custom = period('Dec 15 - January 14, 2027', '2026-12-15', '2027-01-14');

    expect(custom.inLanguage(german), '15. Dez. – 14. Jan. 2027');
    expect(custom.inLanguage(const Locale('en')), 'Dec 15 - January 14, 2027');
  });

  test('a budget without dates keeps the name of the server', () {
    expect(BudgetPeriodName.fromJson({'name': 'October 2026'}).inLanguage(german), 'October 2026');
    expect(BudgetPeriodName.fromJson(null).inLanguage(german), '');
  });
}
