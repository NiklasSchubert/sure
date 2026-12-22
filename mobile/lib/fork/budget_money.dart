import 'dart:math';

import 'package:intl/intl.dart';

import '../utils/amount_parser.dart';
import 'device_locale.dart';

const _defaultMinorUnits = 100;

/// The server's minor units per major unit where they are not hundredths, from
/// config/currencies.yml. intl disagrees for some, like HUF.
const _minorUnits = {
  'BIF': 1, 'BYR': 1, 'CLP': 1, 'DJF': 1, 'GBX': 1, 'GNF': 1, 'HUF': 1, 'ISK': 1, //
  'JPY': 1, 'KMF': 1, 'KRW': 1, 'PYG': 1, 'RWF': 1, 'UGX': 1, 'VND': 1, 'VUV': 1, //
  'XAF': 1, 'XAG': 1, 'XAU': 1, 'XBA': 1, 'XBB': 1, 'XBC': 1, 'XBD': 1, 'XDR': 1, //
  'XOF': 1, 'XPD': 1, 'XPF': 1, 'XPT': 1, 'XTS': 1, //
  'MGA': 5, 'MRU': 5, //
  'BHD': 1000, 'IQD': 1000, 'JOD': 1000, 'KWD': 1000, 'LYD': 1000, 'OMR': 1000, 'TND': 1000, //
  'CLF': 10000, 'BTC': 100000000, 'DOGE': 100000000, 'ETH': 1000000000000000000,
};

/// The server stores no more.
const _maxDecimals = 4;

/// What an amount field holds.
sealed class BudgetAmountInput {}

enum BudgetAmountProblem implements BudgetAmountInput { invalid, tooPrecise }

/// An amount of a budget, never negative when it comes from [parse].
class BudgetMoney implements BudgetAmountInput {
  /// In the server's minor units, its `*_cents`.
  final int cents;
  final String currency;

  const BudgetMoney(this.cents, this.currency);

  static BudgetAmountInput parse(String text, String currency) {
    final String canonical;
    try {
      canonical = AmountParser.canonicalize(text, locale: deviceLocale);
    } on FormatException {
      return BudgetAmountProblem.invalid;
    }
    if (canonical.startsWith('-')) return BudgetAmountProblem.invalid;

    final decimals = decimalsOf(currency);
    final [whole, ...fraction] = canonical.split('.');
    final fractionDigits = fraction.join();
    if (fractionDigits.length > decimals) return BudgetAmountProblem.tooPrecise;

    final scaled = int.tryParse('$whole${fractionDigits.padRight(decimals, '0')}');
    if (scaled == null) return BudgetAmountProblem.invalid;

    final perUnit = _minorUnitsOf(currency);
    final scale = _powerOfTen(decimals);
    if (perUnit >= scale) return BudgetMoney(scaled * (perUnit ~/ scale), currency);

    final scaledPerCent = scale ~/ perUnit;
    final fitsMinorUnits = scaled % scaledPerCent == 0;
    return fitsMinorUnits
        ? BudgetMoney(scaled ~/ scaledPerCent, currency)
        : BudgetAmountProblem.tooPrecise;
  }

  static int decimalsOf(String currency) {
    final perUnit = _minorUnitsOf(currency);
    var decimals = 0;
    while (decimals < _maxDecimals && _powerOfTen(decimals) % perUnit != 0) {
      decimals++;
    }
    return decimals;
  }

  static int _minorUnitsOf(String currency) => _minorUnits[currency] ?? _defaultMinorUnits;

  static int _powerOfTen(int exponent) => pow(10, exponent).toInt();

  /// In major units as the API expects it.
  String get amount {
    final decimals = decimalsOf(currency);
    final perUnit = _minorUnitsOf(currency);
    final scale = _powerOfTen(decimals);
    final scaled = perUnit >= scale ? cents.abs() ~/ (perUnit ~/ scale) : cents.abs() * (scale ~/ perUnit);
    final sign = cents < 0 ? '-' : '';
    final whole = '$sign${scaled ~/ scale}';
    if (decimals == 0) return whole;
    return '$whole.${(scaled % scale).toString().padLeft(decimals, '0')}';
  }

  /// [amount] as the user would type it.
  String get input {
    final usesComma = NumberFormat.decimalPattern(deviceLocale).symbols.DECIMAL_SEP == ',';
    return usesComma ? amount.replaceFirst('.', ',') : amount;
  }

  /// With the currency symbol, for display only.
  String format() {
    return NumberFormat.simpleCurrency(
      locale: deviceLocale,
      name: currency,
      decimalDigits: decimalsOf(currency),
    ).format(cents / _minorUnitsOf(currency));
  }
}
