import 'feature_strings.dart';

class UnreachableStrings extends FeatureStrings {
  const UnreachableStrings(super.locale);
  UnreachableStrings.of(super.context) : super.of();

  String get serverUnreachable => text(
        en: 'Sure cannot be reached at the moment. Please try again.',
        de: 'Sure ist gerade nicht erreichbar. Versuch es noch einmal.',
      );
}
