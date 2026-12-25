import 'feature_strings.dart';

class NewTransactionStrings extends FeatureStrings {
  const NewTransactionStrings(super.locale);
  NewTransactionStrings.of(super.context) : super.of();

  String get nameHint => text(
        en: 'Optional, otherwise the merchant or type',
        de: 'Optional, sonst Händler oder Art',
      );
  String get account => text(en: 'Account', de: 'Konto');
  String get chooseCategory => text(en: 'Choose category', de: 'Kategorie wählen');
  String get noCategoryYet => text(en: 'No category yet', de: 'Noch keine Kategorie');
  String get enterAmount => text(en: 'Enter amount', de: 'Betrag eingeben');
  String get next => text(en: 'Next', de: 'Weiter');
  String get form => text(en: 'Form', de: 'Formular');
  String get openForm => text(en: 'Open the full form', de: 'Ganzes Formular öffnen');
  String get guide => text(
        en: 'Enter transactions step by step',
        de: 'Transaktionen Schritt für Schritt erfassen',
      );
  String get guideHint => text(
        en: 'Asks for name, category and amount one after the other. Turn it off to start with the form.',
        de: 'Fragt nacheinander nach Name, Kategorie und Betrag. Schalte es aus, um gleich im Formular zu beginnen.',
      );
  String get expense => text(en: 'Expense', de: 'Ausgabe');
  String get income => text(en: 'Income', de: 'Einnahme');

  /// The server takes no transaction without a name. Rules and the search for
  /// recurring transactions go by it, so the merchant says more than the type.
  String nameOf({required String typed, required String? merchant, required String nature}) {
    final entered = typed.trim();
    if (entered.isNotEmpty) return entered;
    return merchant ?? (nature == 'income' ? income : expense);
  }
}
