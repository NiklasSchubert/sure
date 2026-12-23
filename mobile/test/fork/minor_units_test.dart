import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/minor_units.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  // Some currency symbols contain a dot of their own
  String digits(String formatted) =>
      RegExp(r'\d[\d,.]*').stringMatch(formatted)!.replaceAll(',', '');

  test('scales as the server does where intl would not', () {
    expect(digits(formatMinorUnits(12500, 'HUF')), '12500');
    expect(digits(formatMinorUnits(150050, 'RSD')), '1500.50');
    expect(digits(formatMinorUnits(1500500, 'IQD')), '1500.500');
    expect(digits(formatMinorUnits(1299, 'EUR')), '12.99');
  });

  test('knows every currency as the server does', () {
    final config = File('../config/currencies.yml').readAsStringSync();
    final entries = RegExp(
      r'^  iso_code: "?(\w+)"?$.*?^  minor_unit_conversion: (\d+)$.*?^  default_precision: (\d+)$',
      multiLine: true,
      dotAll: true,
    ).allMatches(config).toList();
    final currencyCount = RegExp(r'^  iso_code:', multiLine: true).allMatches(config).length;
    expect(entries, hasLength(currencyCount));

    for (final entry in entries) {
      final currency = entry.group(1)!;
      final perUnit = int.parse(entry.group(2)!);
      expect(minorUnitsOf(currency), perUnit, reason: currency);
      expect(decimalsForMinorUnits(perUnit), int.parse(entry.group(3)!), reason: currency);
      expect(double.parse(digits(formatMinorUnits(perUnit, currency))), 1, reason: currency);
    }
  });

  test('takes the factor of the answer when it has one', () {
    expect(digits(formatMinorUnits(1234, 'EUR', perUnit: 1000)), '1.234');
  });

  test('allows no more decimals than the server stores', () {
    expect(
      [for (final currency in ['EUR', 'HUF', 'JPY', 'KWD', 'MGA', 'BTC']) storedDecimalsOf(currency)],
      [2, 0, 0, 3, 1, 4],
    );
  });

  group('no two currencies look the same on a phone in', () {
    final currencies = RegExp(r'^  iso_code: "?(\w+)"?$', multiLine: true)
        .allMatches(File('../config/currencies.yml').readAsStringSync())
        .map((match) => match.group(1)!)
        .toSet();

    for (final (locale, expected) in [
      (const Locale('de', 'DE'), {'EUR': '€', 'USD': r'US$', 'CAD': r'CA$', 'SEK': 'SEK', 'GBP': '£'}),
      (const Locale('en', 'US'), {'USD': r'$', 'CAD': r'CA$', 'AUD': r'AU$', 'EUR': '€'}),
      (const Locale('en', 'CA'), {'CAD': r'$', 'USD': r'US$'}),
      (const Locale('sv', 'SE'), {'SEK': 'kr', 'NOK': 'NOK'}),
      (const Locale('zh', 'CN'), {'CNY': '¥', 'JPY': 'JPY'}),
    ]) {
      test('$locale', () {
        binding.platformDispatcher.localeTestValue = locale;
        addTearDown(binding.platformDispatcher.clearLocaleTestValue);
        String symbolOf(String currency) => moneyFormat(currency).currencySymbol.trim();

        for (final MapEntry(key: currency, value: symbol) in expected.entries) {
          expect(symbolOf(currency), symbol);
        }
        final currenciesBySymbol = <String, List<String>>{};
        for (final currency in currencies) {
          (currenciesBySymbol[symbolOf(currency)] ??= []).add(currency);
        }
        final alike = currenciesBySymbol.values.where((group) => group.length > 1);
        // Cuba's two pesos look the same on the web as well
        expect(alike, [
          unorderedEquals(['CUC', 'CUP']),
        ]);
      });
    }
  });
}
