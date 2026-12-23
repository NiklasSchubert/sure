import 'package:intl/intl.dart';

import 'device_locale.dart';

/// The amount parser drops separators other than these two, like the Persian
/// one, and would read 15.99 as 1599.
String get amountInputLocale =>
    const {'.', ','}.contains(_decimalSeparator(deviceLocale)) ? deviceLocale : 'en';

/// The server's exact decimal in the way the phone writes numbers, without
/// going through a floating point number.
String amountInputText(String decimal) {
  final unsigned = decimal.replaceFirst('-', '');
  if (unsigned.isEmpty) return '';

  final [whole, ...rest] = unsigned.split('.');
  final significant = (rest.firstOrNull ?? '').replaceFirst(RegExp(r'0+$'), '');
  if (significant.isEmpty) return whole;

  final separator = _decimalSeparator(amountInputLocale);
  return '$whole$separator${significant.padRight(2, '0')}';
}

/// [decimal] with the phone's separator and all of its digits.
String localizedDecimal(String decimal) =>
    decimal.replaceFirst('.', _decimalSeparator(amountInputLocale));

String _decimalSeparator(String locale) =>
    NumberFormat.decimalPattern(locale).symbols.DECIMAL_SEP;
