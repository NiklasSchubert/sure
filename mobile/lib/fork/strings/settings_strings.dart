import 'feature_strings.dart';

class SettingsStrings extends FeatureStrings {
  const SettingsStrings(super.locale);
  SettingsStrings.of(super.context) : super.of();

  String get title => text(en: 'Settings', de: 'Einstellungen');
  String get hideAmounts => text(en: 'Hide amounts', de: 'Beträge ausblenden');
  String get showAmounts => text(en: 'Show amounts', de: 'Beträge einblenden');
  String get moreActions => text(en: 'More actions', de: 'Weitere Aktionen');
}
