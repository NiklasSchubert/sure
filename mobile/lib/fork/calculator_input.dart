import 'package:flutter/foundation.dart';

import 'decimal_text.dart';
import 'minor_units.dart';

const _maxTypedDecimals = 8;
const _shownDecimals = 2;

enum CalculatorOperator {
  plus('+'),
  minus('−'),
  times('×'),
  dividedBy('÷');

  final String symbol;

  const CalculatorOperator(this.symbol);
}

/// Why a calculation has no amount.
enum CalculatorProblem { divisionByZero, negative, tooLarge }

/// Without an amount and without a problem there is nothing to calculate yet.
typedef CalculatorOutcome = ({String? amount, CalculatorProblem? problem});

/// A calculation while it is typed. Numbers are plain decimals like "12.50",
/// as typed, and are calculated exactly.
@immutable
class CalculatorInput {
  static const empty = CalculatorInput._(steps: [], number: '');

  /// The numbers before [number], each with the operator that follows it.
  final List<({String number, CalculatorOperator operator})> steps;

  /// The number being typed, empty right after an operator.
  final String number;

  /// Whether [number] is an amount to start from, which a digit replaces.
  final bool isStartAmount;

  /// Whether [number] came from the server, which can hold more decimals than
  /// the currency has. It stays exact until something is typed.
  final bool _isStored;

  const CalculatorInput._({
    required this.steps,
    required this.number,
    this.isStartAmount = false,
    bool isStored = false,
  }) : _isStored = isStored;

  factory CalculatorInput.startingWith(String amount) => CalculatorInput._start(amount);

  /// Empty without an [amount].
  factory CalculatorInput.startingWithStored(String? amount) =>
      amount == null ? empty : CalculatorInput._start(amount, isStored: true);

  factory CalculatorInput._start(String amount, {bool isStored = false}) {
    final [whole, ...fraction] = normalizeDecimal(amount).split('.');
    final shownFraction = fraction.map((digits) => digits.padRight(_shownDecimals, '0'));
    return CalculatorInput._(
      steps: const [],
      number: [whole, ...shownFraction].join('.'),
      isStartAmount: true,
      isStored: isStored,
    );
  }

  bool get isEmpty => steps.isEmpty && number.isEmpty;

  CalculatorInput withDigit(String digit) {
    if (isStartAmount || number == '0') return _typing(digit);

    final [whole, ...fraction] = number.split('.');
    final isFull = fraction.isEmpty
        ? whole.length >= maxStoredWholeDigits
        : fraction.single.length >= _maxTypedDecimals;
    return isFull ? this : _typing('$number$digit');
  }

  CalculatorInput withDecimalSeparator() {
    if (isStartAmount || number.isEmpty) return _typing('0.');
    return number.contains('.') ? this : _typing('$number.');
  }

  /// A second operator in a row replaces the first.
  CalculatorInput withOperator(CalculatorOperator operator) {
    if (isEmpty) return this;
    if (number.isEmpty) return withoutLast().withOperator(operator);
    final isFractionMissing = number.endsWith('.');
    final finished = isFractionMissing ? number.substring(0, number.length - 1) : number;
    return CalculatorInput._(
      steps: [...steps, (number: finished, operator: operator)],
      number: '',
    );
  }

  CalculatorInput withoutLast() {
    if (isEmpty) return this;
    if (number.isNotEmpty) return _typing(number.substring(0, number.length - 1));
    return CalculatorInput._(
      steps: steps.sublist(0, steps.length - 1),
      number: steps.last.number,
    );
  }

  CalculatorInput _typing(String number) => CalculatorInput._(steps: steps, number: number);

  /// Rounded half up to the decimals [currency] can store. An operator at the
  /// end counts only once a number follows.
  CalculatorOutcome outcomeIn(String currency) {
    if (isEmpty) return (amount: null, problem: null);
    if (_isStored) return (amount: normalizeDecimal(number), problem: null);

    final exact = _calculate();
    if (exact == null) return (amount: null, problem: CalculatorProblem.divisionByZero);

    final decimals = storedDecimalsOf(currency);
    final units = exact.roundedTo(decimals);
    if (units.isNegative) return (amount: null, problem: CalculatorProblem.negative);

    final digits = units.toString().padLeft(decimals + 1, '0');
    final wholeLength = digits.length - decimals;
    if (wholeLength > maxStoredWholeDigits) return (amount: null, problem: CalculatorProblem.tooLarge);

    final fraction = digits.substring(wholeLength);
    return (
      amount: normalizeDecimal('${digits.substring(0, wholeLength)}.$fraction'),
      problem: null,
    );
  }

  /// Null when it divides by zero.
  _Fraction? _calculate() {
    final numbers = [
      for (final step in steps) step.number,
      if (number.isNotEmpty) number,
    ].map(_Fraction.parse).toList();

    var sum = _Fraction.parse('0');
    var product = numbers.first;
    for (final (index, next) in numbers.skip(1).indexed) {
      switch (steps[index].operator) {
        case CalculatorOperator.times:
          product = product * next;
        case CalculatorOperator.dividedBy:
          if (next.isZero) return null;
          product = product / next;
        case CalculatorOperator.plus:
          sum = sum + product;
          product = next;
        case CalculatorOperator.minus:
          sum = sum + product;
          product = -next;
      }
    }
    return sum + product;
  }
}

/// The [denominator] is always positive, as only typed numbers divide.
class _Fraction {
  final BigInt numerator;
  final BigInt denominator;

  const _Fraction(this.numerator, this.denominator);

  factory _Fraction.parse(String decimal) {
    final [whole, ...rest] = decimal.split('.');
    final fraction = rest.join();
    return _Fraction(BigInt.parse('$whole$fraction'), _powerOfTen(fraction.length));
  }

  static BigInt _powerOfTen(int exponent) => BigInt.from(10).pow(exponent);

  bool get isZero => numerator == BigInt.zero;

  _Fraction operator +(_Fraction other) => _Fraction(
        numerator * other.denominator + other.numerator * denominator,
        denominator * other.denominator,
      );

  _Fraction operator -() => _Fraction(-numerator, denominator);

  _Fraction operator *(_Fraction other) =>
      _Fraction(numerator * other.numerator, denominator * other.denominator);

  _Fraction operator /(_Fraction other) =>
      _Fraction(numerator * other.denominator, denominator * other.numerator);

  /// In units of the last of [decimals], half away from zero.
  BigInt roundedTo(int decimals) {
    final two = BigInt.two;
    final scaled = numerator.abs() * _powerOfTen(decimals);
    final rounded = (scaled * two + denominator) ~/ (denominator * two);
    return numerator.isNegative ? -rounded : rounded;
  }
}
