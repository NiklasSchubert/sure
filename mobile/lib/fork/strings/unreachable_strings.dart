import 'feature_strings.dart';

class UnreachableStrings extends FeatureStrings {
  const UnreachableStrings(super.locale);
  UnreachableStrings.of(super.context) : super.of();

  String get serverUnreachable => text(
        en: 'Sure cannot be reached at the moment. Please try again.',
        de: 'Sure ist gerade nicht erreichbar. Versuch es noch einmal.',
      );

  String deletedLater(int count) => text(
        en: count == 1
            ? 'The transaction will be deleted once Sure can be reached'
            : '$count transactions will be deleted once Sure can be reached',
        de: count == 1
            ? 'Die Transaktion wird gelöscht, sobald Sure erreichbar ist'
            : '$count Transaktionen werden gelöscht, sobald Sure erreichbar ist',
      );
}
