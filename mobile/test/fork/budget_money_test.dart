import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/budget_money.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  void usePhone(Locale locale) {
    binding.platformDispatcher.localeTestValue = locale;
    addTearDown(binding.platformDispatcher.clearLocaleTestValue);
  }

  (int, String) parse(String text, String currency) {
    final money = BudgetMoney.parse(text, currency) as BudgetMoney;
    return (money.cents, money.amount);
  }

  test('reads a decimal comma and a decimal point', () {
    usePhone(const Locale('de', 'DE'));

    expect(parse('12,5', 'EUR'), (1250, '12.50'));
    expect(parse('12.50', 'EUR'), (1250, '12.50'));
    expect(parse('1.234,56', 'EUR'), (123456, '1234.56'));
  });

  test('keeps amounts exact that floating point would round', () {
    expect(parse('90071992547409.93', 'EUR'), (9007199254740993, '90071992547409.93'));
  });

  test('fills a field with text that reads as the same amount', () {
    for (final locale in [const Locale('en', 'US'), const Locale('de', 'DE')]) {
      usePhone(locale);
      for (final currency in ['EUR', 'JPY', 'HUF', 'KWD', 'MGA', 'BTC']) {
        for (final cents in [0, 1, 1234, 500000]) {
          // The server stores four decimals at most
          final storable = currency == 'BTC' ? cents * 10000 : cents;
          final input = BudgetMoney(storable, currency).input;
          expect(parse(input, currency).$1, storable, reason: '$locale $currency $input');
        }
      }
    }
  });

  test('one unit of every currency the server knows is one', () {
    final config = File('../config/currencies.yml').readAsStringSync();
    final entries = RegExp(
      r'^  iso_code: "?(\w+)"?$.*?^  minor_unit_conversion: (\d+)$',
      multiLine: true,
      dotAll: true,
    ).allMatches(config).toList();
    expect(entries, hasLength(RegExp(r'^  iso_code:', multiLine: true).allMatches(config).length));

    for (final entry in entries) {
      final currency = entry.group(1)!;
      expect(parse('1', currency).$1, int.parse(entry.group(2)!), reason: currency);
      expect(num.parse(parse('1', currency).$2), 1, reason: currency);
    }
  });

  test('formats with the decimals of the currency', () {
    expect(const BudgetMoney(500, 'JPY').format(), endsWith('500'));
    expect(const BudgetMoney(50000, 'EUR').format(), endsWith('500.00'));
    expect(const BudgetMoney(7, 'MGA').format(), endsWith('1.4'));
  });

  test('refuses what is no amount', () {
    for (final text in ['', 'abc', '-5', '99999999999999999999']) {
      expect(BudgetMoney.parse(text, 'EUR'), BudgetAmountProblem.invalid, reason: text);
    }
  });

  test('refuses more decimals than the currency or the server has', () {
    for (final (text, currency) in [
      ('1.005', 'USD'),
      ('0.5', 'JPY'),
      ('0.3', 'MGA'),
      ('0.00001', 'BTC'),
    ]) {
      expect(BudgetMoney.parse(text, currency), BudgetAmountProblem.tooPrecise, reason: '$text $currency');
    }
  });
}
