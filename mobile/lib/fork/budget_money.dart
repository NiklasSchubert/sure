import 'dart:math';

import 'package:intl/intl.dart';

import '../utils/amount_parser.dart';
import 'device_locale.dart';
import 'minor_units.dart';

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

    final decimals = storedDecimalsOf(currency);
    final [whole, ...fraction] = canonical.split('.');
    final fractionDigits = fraction.join();
    if (fractionDigits.length > decimals) return BudgetAmountProblem.tooPrecise;

    final scaled = int.tryParse('$whole${fractionDigits.padRight(decimals, '0')}');
    if (scaled == null) return BudgetAmountProblem.invalid;

    final perUnit = minorUnitsOf(currency);
    final scale = _powerOfTen(decimals);
    if (perUnit >= scale) return BudgetMoney(scaled * (perUnit ~/ scale), currency);

    final scaledPerCent = scale ~/ perUnit;
    final fitsMinorUnits = scaled % scaledPerCent == 0;
    return fitsMinorUnits
        ? BudgetMoney(scaled ~/ scaledPerCent, currency)
        : BudgetAmountProblem.tooPrecise;
  }

  static int _powerOfTen(int exponent) => pow(10, exponent).toInt();

  /// In major units as the API expects it.
  String get amount {
    final decimals = storedDecimalsOf(currency);
    final perUnit = minorUnitsOf(currency);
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
  String format() => formatMajorUnits(
        cents / minorUnitsOf(currency),
        currency,
        decimals: storedDecimalsOf(currency),
      );
}
