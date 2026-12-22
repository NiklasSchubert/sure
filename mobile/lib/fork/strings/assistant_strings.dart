import 'feature_strings.dart';

class AssistantStrings extends FeatureStrings {
  const AssistantStrings(super.locale);
  AssistantStrings.of(super.context) : super.of();

  String get moreSubtitle => text(
        en: 'Ask questions about your finances',
        de: 'Stell Fragen zu deinen Finanzen',
      );
}
