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
