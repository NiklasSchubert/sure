import 'dart:math';

import 'package:intl/intl.dart';

import '../utils/amount_parser.dart';
import 'amount_input.dart';
import 'device_locale.dart';
import 'minor_units.dart';

/// The server stores 15 digits before the decimal point.
const _maxWholeDigits = 15;

/// [text] as the exact decimal the API expects. Null when it is not a number,
/// is negative, or has more decimals than [currency] can hold.
String? canonicalTransferAmount(String text, String currency) {
  final String canonical;
  try {
    canonical = AmountParser.canonicalize(text, locale: amountInputLocale);
  } on FormatException {
    return null;
  }
  if (canonical.startsWith('-')) return null;

  final [whole, ...fraction] = canonical.split('.');
  final isTooPrecise = fraction.join().length > storedDecimalsOf(currency);
  return whole.length > _maxWholeDigits || isTooPrecise ? null : canonical;
}

bool isZeroAmount(String canonical) => !canonical.contains(RegExp('[1-9]'));

/// What [amount] is worth at [rate], for display only.
String formatConvertedAmount(String amount, String rate, String currency) => formatMajorUnits(
      double.parse(amount) * double.parse(rate),
      currency,
      decimals: storedDecimalsOf(currency),
    );

/// Small rates like IDR to EUR keep their digits.
String formatExchangeRate(String rate) {
  const significantDigits = 5;
  final parsed = double.parse(rate);
  final magnitude = parsed > 0 ? (log(parsed) / ln10).floor() : 0;
  final decimals = max(2, significantDigits - 1 - magnitude);
  final format = NumberFormat.decimalPattern(deviceLocale)..maximumFractionDigits = decimals;
  return format.format(parsed);
}
