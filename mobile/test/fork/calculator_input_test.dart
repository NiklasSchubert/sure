import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/calculator_input.dart';

const _operators = {
  '+': CalculatorOperator.plus,
  '-': CalculatorOperator.minus,
  '*': CalculatorOperator.times,
  '/': CalculatorOperator.dividedBy,
};

/// "<" deletes the last character.
CalculatorInput _type(String keys, {CalculatorInput from = CalculatorInput.empty}) =>
    keys.split('').fold(from, (input, key) {
      if (key == '<') return input.withoutLast();
      if (key == '.') return input.withDecimalSeparator();
      final operator = _operators[key];
      return operator == null ? input.withDigit(key) : input.withOperator(operator);
    });

String _textOf(CalculatorInput input) => [
      for (final step in input.steps) '${step.number}${step.operator.symbol}',
      input.number,
    ].join();

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => binding.platformDispatcher.localeTestValue = const Locale('en', 'US'));
  tearDown(binding.platformDispatcher.clearLocaleTestValue);

  for (final (keys, currency, amount) in [
    ('12.50', 'EUR', '12.5'),
    ('0.1+0.2', 'EUR', '0.3'),
    ('2+3*4', 'EUR', '14'),
    ('20-6/3*2', 'EUR', '16'),
    ('10/4*2', 'EUR', '5'),
    ('1/3*3', 'EUR', '1'),
    ('10/3', 'EUR', '3.33'),
    ('20/3', 'EUR', '6.67'),
    ('1.005', 'EUR', '1.01'),
    ('1.0049', 'EUR', '1'),
    ('999999999999999*3/3', 'EUR', '999999999999999'),
    ('1000/3', 'JPY', '333'),
    ('2.5', 'JPY', '3'),
    ('2.5', 'HUF', '3'),
    ('10/3', 'KWD', '3.333'),
    ('1.2345', 'KWD', '1.235'),
    ('5-5', 'EUR', '0'),
    ('5-5.001', 'EUR', '0'),
    ('12+', 'EUR', '12'),
    ('12.', 'EUR', '12'),
    ('12*3-', 'EUR', '36'),
  ]) {
    test('$keys in $currency is $amount', () {
      expect(_type(keys).outcomeIn(currency), (amount: amount, problem: null));
    });
  }

  for (final (keys, problem) in [
    ('5/0', CalculatorProblem.divisionByZero),
    ('5/0.00+3', CalculatorProblem.divisionByZero),
    ('5-6', CalculatorProblem.negative),
    ('999999999999999+1', CalculatorProblem.tooLarge),
    ('999999999999999.999', CalculatorProblem.tooLarge),
  ]) {
    test('$keys has no amount', () {
      expect(_type(keys).outcomeIn('EUR'), (amount: null, problem: problem));
    });
  }

  test('nothing typed is neither an amount nor a problem', () {
    for (final input in [_type(''), _type('+'), _type('-*'), _type('5<')]) {
      expect(input.isEmpty, isTrue);
      expect(input.outcomeIn('EUR'), (amount: null, problem: null));
    }
  });

  for (final (keys, text) in [
    ('007', '7'),
    ('0.05', '0.05'),
    ('.5', '0.5'),
    ('1.2.3', '1.23'),
    ('12+-3', '12−3'),
    ('12.+3', '12+3'),
    ('12.50+3', '12.50+3'),
    ('5+.5', '5+0.5'),
    ('12+3<', '12+'),
    ('12+3<<', '12'),
    ('12+3<<<', '1'),
    ('<', ''),
    ('1234567890123456', '123456789012345'),
    ('1.1234567891', '1.12345678'),
  ]) {
    test('"$keys" is shown as "$text"', () => expect(_textOf(_type(keys)), text));
  }

  group('starting with 12.5', () {
    final start = CalculatorInput.startingWith('12.5');

    for (final (keys, text) in [
      ('', '12.50'),
      ('7', '7'),
      ('.', '0.'),
      ('+7', '12.50+7'),
      ('<', '12.5'),
      ('<9', '12.59'),
    ]) {
      test('"$keys" gives "$text"', () => expect(_textOf(_type(keys, from: start)), text));
    }

    test('an operator goes on with the exact amount', () {
      expect(_type('*3', from: start).outcomeIn('EUR').amount, '37.5');
    });
  });

  test('a whole or missing amount to start from has no decimals', () {
    expect(_textOf(CalculatorInput.startingWith('1000.0')), '1000');
    expect(CalculatorInput.startingWithStored(null).isEmpty, isTrue);
  });

  test('a stored amount stays exact until something is typed', () {
    final stored = CalculatorInput.startingWithStored('12.3456');
    expect(stored.outcomeIn('EUR').amount, '12.3456');
    expect(_type('+0', from: stored).outcomeIn('EUR').amount, '12.35');
    expect(CalculatorInput.startingWith('12.3456').outcomeIn('EUR').amount, '12.35');
  });
}
