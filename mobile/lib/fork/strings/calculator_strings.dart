import '../calculator_input.dart';
import 'feature_strings.dart';

class CalculatorStrings extends FeatureStrings {
  const CalculatorStrings(super.locale);
  CalculatorStrings.of(super.context) : super.of();

  String get amount => text(en: 'Amount', de: 'Betrag');
  String get setAmount => text(en: 'Set amount', de: 'Übernehmen');
  String get decimalSeparator => text(en: 'Decimal separator', de: 'Dezimaltrennzeichen');
  String get deleteLast => text(en: 'Delete last character', de: 'Letztes Zeichen löschen');
  String get clear => text(en: 'clear everything', de: 'alles löschen');

  String nameOf(CalculatorOperator operator) => switch (operator) {
        CalculatorOperator.plus => text(en: 'plus', de: 'plus'),
        CalculatorOperator.minus => text(en: 'minus', de: 'minus'),
        CalculatorOperator.times => text(en: 'times', de: 'mal'),
        CalculatorOperator.dividedBy => text(en: 'divided by', de: 'geteilt durch'),
      };

  String get needsPositive => text(
        en: 'Enter an amount above zero',
        de: 'Gib einen Betrag über null ein',
      );
  String problem(CalculatorProblem problem) => switch (problem) {
        CalculatorProblem.divisionByZero => text(
            en: "You can't divide by zero",
            de: 'Durch null lässt sich nicht teilen',
          ),
        CalculatorProblem.negative => text(
            en: "The amount can't be below zero",
            de: 'Der Betrag kann nicht unter null liegen',
          ),
        CalculatorProblem.tooLarge => text(
            en: 'This amount is too large',
            de: 'Dieser Betrag ist zu groß',
          ),
      };
}
