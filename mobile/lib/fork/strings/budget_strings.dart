import 'feature_strings.dart';

class BudgetStrings extends FeatureStrings {
  const BudgetStrings(super.locale);
  BudgetStrings.of(super.context) : super.of();

  String get editBudget => text(en: 'Edit budget', de: 'Budget bearbeiten');
  String get notSetUp => text(
        en: 'No spending limits are set for this month yet. Tap the pencil at the top to set them.',
        de: 'Für diesen Monat sind noch keine Ausgabenlimits festgelegt. Tippe oben auf den Stift, um sie festzulegen.',
      );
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

  String get noClearAnswer => text(
        en: 'No clear answer from the server, the change may have gone through. Check the budget before you try again.',
        de: 'Keine eindeutige Antwort vom Server, die Änderung kann trotzdem angekommen sein. Sieh dir das Budget an, bevor du es noch einmal versuchst.',
      );

  String get moveMoney => text(en: 'Move money', de: 'Geld verschieben');
  String get move => text(en: 'Move', de: 'Verschieben');
  String get moveFrom => text(en: 'From', de: 'Von');
  String get moveTo => text(en: 'To', de: 'Nach');
  String get moveSourceTitle => text(en: 'Move from', de: 'Verschieben von');
  String get moveTargetTitle => text(en: 'Move to', de: 'Verschieben nach');
  String get moveAmount => text(en: 'Amount', de: 'Betrag');
  String get chooseCategory => text(en: 'Choose a category', de: 'Wähl eine Kategorie');
  String get moneyMoved => text(en: 'Money moved', de: 'Geld verschoben');
  String get moveAmountNotValid => text(
        en: 'Enter an amount greater than zero',
        de: 'Gib einen Betrag größer als null ein',
      );
  String get moveTooMuch => text(
        en: 'That is more than this category can give',
        de: 'Das ist mehr, als diese Kategorie abgeben kann',
      );
  String get sourceHasLess => text(
        en: 'This category has less to give by now. Check the budget and try again.',
        de: 'Diese Kategorie kann inzwischen weniger abgeben. Sieh dir das Budget an und versuch es noch einmal.',
      );
  String get moveFailed => text(
        en: 'Could not move the money',
        de: 'Das Geld konnte nicht verschoben werden',
      );
  String get moveUnsupported => text(
        en: 'The server cannot move money between categories yet',
        de: 'Der Server kann noch kein Geld zwischen Kategorien verschieben',
      );

  String available(String amount) => text(en: '$amount available', de: '$amount verfügbar');

  String get rollover => text(en: 'Rollover', de: 'Übertrag');
  String get rolloverExplanation => text(
        en: 'Carries what is left of this category into the next month. Also applies to all later months.',
        de: 'Überträgt nicht ausgegebenes Geld dieser Kategorie in den nächsten Monat. Gilt auch für alle späteren Monate.',
      );
  String get rolloverWhileShared => text(
        en: 'Nothing is carried as long as this category shares its parent\'s budget.',
        de: 'Solange diese Kategorie das Budget der Oberkategorie teilt, wird nichts übertragen.',
      );
  String get rolloverFailed => text(
        en: 'Could not change the rollover',
        de: 'Der Übertrag konnte nicht geändert werden',
      );
  String get rolloverUnclear => text(
        en: 'No clear answer from the server, the rollover may have changed. You can switch it again.',
        de: 'Keine eindeutige Antwort vom Server, der Übertrag kann trotzdem geändert sein. Du kannst ihn noch einmal umschalten.',
      );
  String get rolloverUnsupported => text(
        en: 'The server cannot change the rollover from the app yet',
        de: 'Der Server kann den Übertrag noch nicht über die App ändern',
      );

  String get setUpBudget => text(en: 'Set up a budget', de: 'Budget einrichten');
  String get household => text(en: 'Household', de: 'Haushalt');
  String get copyBudget => text(en: 'Copy budget', de: 'Budget übernehmen');
  String get alreadySetUp => text(
        en: 'This budget has already been set up',
        de: 'Dieses Budget ist bereits eingerichtet',
      );
  String get copyFailed => text(
        en: 'Could not copy the budget',
        de: 'Das Budget konnte nicht übernommen werden',
      );
  String get copyUnsupported => text(
        en: 'The server cannot copy budgets yet',
        de: 'Der Server kann noch keine Budgets übernehmen',
      );

  String copyOffer({required String target, required String source}) => text(
        en: 'You can copy the budget for $target from $source.',
        de: 'Du kannst das Budget für $target aus $source übernehmen.',
      );
  String budgetCopied(String source) => text(
        en: 'Budget copied from $source',
        de: 'Budget aus $source übernommen',
      );
}
