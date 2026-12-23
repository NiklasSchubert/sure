import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/models/account.dart';

void main() {
  Account account(String balance, String currency) => Account(
        id: '1',
        name: 'Account',
        balance: balance,
        currency: currency,
        accountType: 'depository',
        classification: 'asset',
      );

  // As Money#format writes them in English
  for (final (balance, currency, amount) in [
    ('€1,234.50', 'EUR', 1234.5),
    ('-€1,234.50', 'EUR', -1234.5),
    ('€0.05', 'EUR', 0.05),
    ('1 234,50 kr', 'SEK', 1234.5),
    ('-1 234,50 kr', 'SEK', -1234.5),
    ('1 234,50 zł', 'PLN', 1234.5),
    ('1 234,50 Kč', 'CZK', 1234.5),
    ('1.234,50 kr.', 'DKK', 1234.5),
    (r'CL$1.234.567', 'CLP', 1234567.0),
    ('1 234 Ft', 'HUF', 1234.0),
    ('¥1,234', 'JPY', 1234.0),
    ('-¥1,234', 'JPY', -1234.0),
    ('د.ك1,234.567', 'KWD', 1234.567),
    ('', 'EUR', 0.0),
  ]) {
    test('reads "$balance" of $currency', () {
      expect(account(balance, currency).balanceAsDouble, amount);
    });
  }
}
