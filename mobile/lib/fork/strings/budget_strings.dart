import 'feature_strings.dart';

class BudgetStrings extends FeatureStrings {
  const BudgetStrings(super.locale);
  BudgetStrings.of(super.context) : super.of();

  String get editBudget => text(en: 'Edit budget', de: 'Budget bearbeiten');
  String get budgetedSpending => text(en: 'Budgeted spending', de: 'Geplante Ausgaben');
  String get expectedIncome => text(en: 'Expected income', de: 'Erwartete Einnahmen');
  String get amountNotValid => text(
        en: 'Enter an amount of 0 or more',
        de: 'Gib einen Betrag von mindestens 0 ein',
      );
  String get saveFailed => text(
        en: 'Could not save the budget',
        de: 'Das Budget konnte nicht gespeichert werden',
      );
  String get notEditable => text(
        en: 'This budget is shared with you read-only',
        de: 'Dieses Budget ist nur zum Ansehen mit dir geteilt',
      );

  String amountTooPrecise(int decimals) => switch (decimals) {
        0 => text(
            en: 'Enter an amount without decimal places',
            de: 'Gib einen Betrag ohne Nachkommastellen ein',
          ),
        1 => text(
            en: 'Enter at most 1 decimal place',
            de: 'Gib höchstens 1 Nachkommastelle ein',
          ),
        _ => text(
            en: 'Enter at most $decimals decimal places',
            de: 'Gib höchstens $decimals Nachkommastellen ein',
          ),
      };

  String editCategoryBudget(String name) => text(en: 'Budget for $name', de: 'Budget für $name');
}
