import '../app_accent.dart';
import 'feature_strings.dart';

class AppearanceStrings extends FeatureStrings {
  const AppearanceStrings(super.locale);
  AppearanceStrings.of(super.context) : super.of();

  String get useSystemColors => text(en: 'Use system colors', de: 'Systemfarben verwenden');
  String get useSystemColorsHint => text(
        en: 'Matches the app to your wallpaper',
        de: 'Passt die App an dein Hintergrundbild an',
      );
  String get accentColor => text(en: 'Accent color', de: 'Akzentfarbe');

  String accentName(AppAccent accent) => switch (accent) {
        AppAccent.green => text(en: 'Green', de: 'Grün'),
        AppAccent.teal => text(en: 'Teal', de: 'Petrol'),
        AppAccent.blue => text(en: 'Blue', de: 'Blau'),
        AppAccent.indigo => text(en: 'Indigo', de: 'Indigo'),
        AppAccent.purple => text(en: 'Purple', de: 'Lila'),
        AppAccent.pink => text(en: 'Pink', de: 'Pink'),
        AppAccent.red => text(en: 'Red', de: 'Rot'),
        AppAccent.orange => text(en: 'Orange', de: 'Orange'),
        AppAccent.yellow => text(en: 'Yellow', de: 'Gelb'),
      };
}
