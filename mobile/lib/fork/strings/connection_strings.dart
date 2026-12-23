import 'feature_strings.dart';

/// What upstream's setup and settings have no words for.
class ConnectionStrings extends FeatureStrings {
  const ConnectionStrings(super.locale);
  ConnectionStrings.of(super.context) : super.of();

  String get unreachable => text(
        en: 'No answer from this address. Check the URL and your internet connection.',
        de: 'Unter dieser Adresse antwortet nichts. Prüf die URL und deine Internetverbindung.',
      );
  String get notSaved => text(
        en: 'The settings could not be saved. Please try again.',
        de: 'Die Einstellungen konnten nicht gespeichert werden. Versuch es noch einmal.',
      );
  String get signOutFailed => text(
        en: 'Signing out did not work. Please try again.',
        de: 'Das Abmelden hat nicht geklappt. Versuch es noch einmal.',
      );
}
