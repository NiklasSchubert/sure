import '../api/fork_api_client.dart';
import 'feature_strings.dart';

class MerchantEnhancementStrings extends FeatureStrings {
  const MerchantEnhancementStrings(super.locale);
  MerchantEnhancementStrings.of(super.context) : super.of();

  String get enhance => text(en: 'Enhance with AI', de: 'Mit KI ergänzen');
  String missingWebsites(int count) => text(
        en: count == 1
            ? '1 provider merchant is missing its website. AI can find websites, show logos and merge duplicates.'
            : '$count provider merchants are missing their website. AI can find websites, show logos and merge duplicates.',
        de: count == 1
            ? 'Bei 1 Anbieter-Händler fehlt die Website. Die KI kann Websites erkennen, Logos anzeigen und Duplikate zusammenführen.'
            : 'Bei $count Anbieter-Händlern fehlt die Website. Die KI kann Websites erkennen, Logos anzeigen und Duplikate zusammenführen.',
      );
  String get running => text(
        en: 'AI is enhancing your provider merchants. Pull down to see how far it is.',
        de: 'Die KI ergänzt deine Anbieter-Händler. Zieh nach unten, um den Stand zu sehen.',
      );
  String get _startFailed => text(
        en: 'Could not start the enhancement',
        de: 'Die Ergänzung konnte nicht gestartet werden',
      );

  String failure(ForkApiException error) {
    if (error.isUnsentWrite) return neverSent;
    if (error.isUnauthorized) return signInAgain;
    return error.message ?? _startFailed;
  }
}
