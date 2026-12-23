import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/transfer_amount.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  void usePhone(Locale locale) {
    binding.platformDispatcher.localeTestValue = locale;
    addTearDown(binding.platformDispatcher.clearLocaleTestValue);
  }

  test('reads amounts the way the phone writes them', () {
    usePhone(const Locale('de', 'DE'));
    expect(canonicalTransferAmount('1.234,56', 'EUR'), '1234.56');

    usePhone(const Locale('en', 'US'));
    expect(canonicalTransferAmount('1,234.56', 'EUR'), '1234.56');
  });

  test('takes as many decimals as the currency has', () {
    usePhone(const Locale('en', 'US'));
    for (final (text, currency, expected) in [
      ('12.345', 'KWD', '12.345'),
      ('12.3456', 'KWD', null),
      ('12.345', 'EUR', null),
      ('1200', 'JPY', '1200'),
      ('1200.5', 'JPY', null),
      ('1200.50', 'HUF', null),
      ('1200.00', 'HUF', '1200'),
      ('0.1234', 'BTC', '0.1234'),
      ('25.5', 'ETH', '25.5'),
    ]) {
      expect(canonicalTransferAmount(text, currency), expected, reason: '$text $currency');
    }
  });

  test('keeps every digit of a large amount and refuses more than fit', () {
    usePhone(const Locale('en', 'US'));
    expect(canonicalTransferAmount('999999999999999.99', 'EUR'), '999999999999999.99');
    expect(canonicalTransferAmount('1000000000000000', 'EUR'), isNull);
  });

  test('refuses what is no amount', () {
    usePhone(const Locale('en', 'US'));
    for (final text in ['', 'abc', '-5', '(5)']) {
      expect(canonicalTransferAmount(text, 'EUR'), isNull, reason: text);
    }
  });

  test('tells zero from small amounts', () {
    expect(isZeroAmount('0'), isTrue);
    expect(isZeroAmount('0.0001'), isFalse);
  });

  test('small rates keep their digits', () {
    usePhone(const Locale('en', 'US'));
    expect(formatExchangeRate('0.000052341'), '0.000052341');
    expect(formatExchangeRate('16234.5678'), '16,234.57');
    expect(formatExchangeRate('1.16234567'), '1.1623');
  });

  test('converts for display in the precision of the target', () {
    usePhone(const Locale('en', 'US'));
    expect(formatConvertedAmount('10', '162.5', 'JPY'), '¥1,625');
    expect(formatConvertedAmount('10', '0.30712', 'KWD'), contains('3.071'));
  });
}
