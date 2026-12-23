import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/decimal_text.dart';
import 'package:sure_mobile/fork/device_locale.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> useLocale(String language, String country) async {
    binding.platformDispatcher.localeTestValue = Locale(language, country);
    binding.platformDispatcher.localesTestValue = [Locale(language, country)];
    addTearDown(binding.platformDispatcher.clearLocaleTestValue);
    addTearDown(binding.platformDispatcher.clearLocalesTestValue);
    await loadDeviceDateFormats();
  }

  const german = {
    '1.234,50': '1234.5',
    '1234,5': '1234.5',
    '1.234': '1234',
    '0.125': '0.125',
    '12.3456': '12.3456',
    ',5': '0.5',
    '5,': '5',
    '1 234,5': '1234.5',
    '\u22125': '-5',
    '-0,00': '0',
    '007': '7',
    '0,123456789012345678': '0.123456789012345678',
    '9999999999999999,5': '9999999999999999.5',
  };
  for (final MapEntry(key: typed, value: decimal) in german.entries) {
    test('a German phone reads "$typed" as $decimal', () async {
      await useLocale('de', 'DE');
      expect(parseDecimalInput(typed), decimal);
    });
  }

  const american = {'1,234.50': '1234.5', '1,234': '1234', '1.234': '1.234', '0,5': '0.5'};
  for (final MapEntry(key: typed, value: decimal) in american.entries) {
    test('an American phone reads "$typed" as $decimal', () async {
      await useLocale('en', 'US');
      expect(parseDecimalInput(typed), decimal);
    });
  }

  for (final typed in ['', ' ', '-', ',', '12abc', '1,2,3', '1.23.456', '1e5', '--5', '5-']) {
    test('"$typed" is not a number', () async {
      await useLocale('de', 'DE');
      expect(parseDecimalInput(typed), isNull);
    });
  }

  test('shows every digit in the format of the phone', () async {
    await useLocale('de', 'DE');

    expect(formatDecimal('1234567.123456789012345678'), '1.234.567,123456789012345678');
    expect(formatDecimal('-0.0'), '0');
    expect(decimalInput('1234.50'), '1234,5');
    expect(formatDecimalMoney('-1234.5', 'EUR'), '-1.234,50\u00a0€');
    expect(formatDecimalMoney('0.0000000001', 'EUR'), '0,0000000001\u00a0€');
  });

  const amounts = {'HUF': '1.500', 'JPY': '1.500', 'KWD': '1.500,000'};
  for (final MapEntry(key: currency, value: shown) in amounts.entries) {
    test('$currency gets the decimals the server gives it', () async {
      await useLocale('de', 'DE');
      expect(formatDecimalMoney('1500.0', currency), startsWith(shown));
    });
  }

  test('counts digits without the zeros that say nothing', () {
    expect(decimalPlaces('1.2300'), 2);
    expect(wholeDigits('-0012.5'), 2);
    expect(isSameDecimal('10', '10.00'), isTrue);
    expect(isSameDecimal('10', '-10'), isFalse);
    expect(isNegativeDecimal('-0.000000000000000001'), isTrue);
  });

  // The English texts of Money#format, whose separators depend on the currency
  const serverTexts = {
    ('€1,234.50', 'EUR'): '1.234,50\u00a0€',
    ('-€0.05', 'EUR'): '-0,05\u00a0€',
    ('1 234 Ft', 'HUF'): '1.234\u00a0Ft',
    ('¥1,234', 'JPY'): '1.234\u00a0¥',
    ('د.ك1,234.567', 'KWD'): '1.234,567\u00a0KWD',
    (r'$1,234.50', 'USD'): '1.234,50\u00a0US\$',
    (r'CA$1,234.50', 'CAD'): '1.234,50\u00a0CA\$',
    (r'CL$1.234', 'CLP'): '1.234\u00a0CL\$',
  };
  for (final MapEntry(key: (text, currency), value: shown) in serverTexts.entries) {
    test('shows $text as a German phone writes it', () async {
      await useLocale('de', 'DE');
      expect(inPhoneFormat(text, currency), shown);
    });
  }

  test('leaves a text alone that is right or has no amount', () async {
    await useLocale('en', 'US');
    expect(inPhoneFormat('€1,234.50', 'EUR'), '€1,234.50');

    await useLocale('de', 'DE');
    expect(inPhoneFormat('--', 'EUR'), '--');
    expect(inPhoneFormatOrNull(null, 'EUR'), isNull);
  });
}
