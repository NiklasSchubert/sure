import 'feature_strings.dart';

class NotDownloadedStrings extends FeatureStrings {
  const NotDownloadedStrings(super.locale);
  NotDownloadedStrings.of(super.context) : super.of();

  String get loading => text(
        en: 'Loading your transactions…',
        de: 'Deine Transaktionen werden geladen…',
      );
  String get failed => text(
        en: 'Your transactions could not be loaded',
        de: 'Deine Transaktionen konnten nicht geladen werden',
      );
  String get notLoaded => text(
        en: 'Your transactions are not on this phone yet',
        de: 'Deine Transaktionen sind noch nicht auf diesem Handy',
      );
}
