import 'package:flutter/widgets.dart';

/// Base of each feature's texts, with the words several features share.
///
/// They follow the language the app resolved to, not the phone's, so they turn
/// German together with the rest of the app. Any other language gets English.
abstract class FeatureStrings {
  final Locale _locale;

  const FeatureStrings(this._locale);

  FeatureStrings.of(BuildContext context) : _locale = Localizations.localeOf(context);

  @protected
  String text({required String en, required String de}) => _locale.languageCode == 'de' ? de : en;

  String get affectedUnknown => text(
        en: 'Could not count the affected transactions.',
        de: 'Die betroffenen Transaktionen konnten nicht gezählt werden.',
      );
  String get apply => text(en: 'Apply', de: 'Anwenden');
  String get signInAgain => text(
        en: 'Session expired, sign in again',
        de: 'Sitzung abgelaufen, melde dich erneut an',
      );
  String get neverSent => text(
        en: 'Sure cannot be reached at the moment. Nothing was saved. Please try again.',
        de: 'Sure ist gerade nicht erreichbar. Es wurde nichts gespeichert. Versuch es noch einmal.',
      );
  String get discardQuestion => text(
        en: 'Discard your changes?',
        de: 'Änderungen verwerfen?',
      );
  String get keepEditing => text(en: 'Keep editing', de: 'Weiter bearbeiten');
  String get discard => text(en: 'Discard', de: 'Verwerfen');
  String get transfer => text(en: 'Transfer', de: 'Überweisung');
  String get uncategorized => text(en: 'Uncategorized', de: 'Nicht kategorisiert');
}
