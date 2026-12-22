import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/recurring_minor_units.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Some currency symbols contain a dot of their own
  String digits(String formatted) =>
      RegExp(r'\d[\d,.]*').stringMatch(formatted)!.replaceAll(',', '');

  test('scales as the server does where intl would not', () {
    expect(digits(formatMinorUnits(12500, 'HUF')), '12500');
    expect(digits(formatMinorUnits(150050, 'RSD')), '1500.50');
    expect(digits(formatMinorUnits(1500500, 'IQD')), '1500.500');
    expect(digits(formatMinorUnits(1299, 'EUR')), '12.99');
  });

  test('one unit of every currency the server knows reads as one', () {
    final config = File('../config/currencies.yml').readAsStringSync();
    final entries = RegExp(
      r'^  iso_code: "?(\w+)"?$.*?^  minor_unit_conversion: (\d+)$',
      multiLine: true,
      dotAll: true,
    ).allMatches(config).toList();
    final currencyCount = RegExp(r'^  iso_code:', multiLine: true).allMatches(config).length;
    expect(entries, hasLength(currencyCount));

    for (final entry in entries) {
      final currency = entry.group(1)!;
      final formatted = formatMinorUnits(int.parse(entry.group(2)!), currency);
      expect(double.parse(digits(formatted)), 1, reason: currency);
    }
  });
}
