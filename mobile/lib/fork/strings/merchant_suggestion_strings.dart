import '../api/fork_api_client.dart';
import '../merchant_suggestion.dart';
import 'feature_strings.dart';

class MerchantSuggestionStrings extends FeatureStrings {
  const MerchantSuggestionStrings(super.locale);
  MerchantSuggestionStrings.of(super.context) : super.of();

  String get title => text(en: 'Same merchant?', de: 'Derselbe Händler?');
  String open(int count) => text(
        en: count == 1 ? '1 question' : '$count questions',
        de: count == 1 ? '1 Frage' : '$count Fragen',
      );
  String get empty => text(en: 'No open questions', de: 'Keine offenen Fragen');
  String get more => text(
        en: 'More follow once you have answered these.',
        de: 'Weitere folgen, sobald du diese beantwortet hast.',
      );

  String question(MerchantSuggestion suggestion) {
    final target = suggestion.target.name;
    return suggestion.isBrand
        ? text(
            en: 'Probably $target. Merge?',
            de: 'Wahrscheinlich $target. Zusammenführen?',
          )
        : text(
            en: 'Looks like $target. Merge?',
            de: 'Sieht aus wie $target. Zusammenführen?',
          );
  }

  String transactions(int count) => text(
        en: count == 1 ? '1 transaction' : '$count transactions',
        de: count == 1 ? '1 Transaktion' : '$count Transaktionen',
      );
  String get isFinal => text(
        en: 'Merging applies to the whole family and cannot be undone.',
        de: 'Zusammenführen gilt für die ganze Familie und lässt sich nicht rückgängig machen.',
      );
  String get merge => text(en: 'Merge', de: 'Zusammenführen');
  String get chooseAnother => text(en: 'Choose another', de: 'Anderen wählen');
  String get reject => text(en: 'Not the same', de: 'Nicht derselbe');
  String get merged => text(en: 'Merchants merged', de: 'Händler zusammengeführt');
  String get rejected => text(
        en: 'Got it, you will not be asked again',
        de: 'Alles klar, du wirst nicht noch einmal gefragt',
      );

  String get loadFailed => text(
        en: 'Could not load the questions',
        de: 'Die Fragen konnten nicht geladen werden',
      );
  String get _noConnection => text(
        en: 'No connection to the server',
        de: 'Keine Verbindung zum Server',
      );
  String get _notFound => text(
        en: 'This merchant no longer exists',
        de: 'Diesen Händler gibt es nicht mehr',
      );
  String get _unsupported => text(
        en: 'The server cannot suggest merchants to merge yet',
        de: 'Der Server kann noch keine Händler zum Zusammenführen vorschlagen',
      );
  String get _changeFailed => text(
        en: 'That did not work. Please try again.',
        de: 'Das hat nicht geklappt. Versuch es noch einmal.',
      );

  /// [fallback] stands in when the server only says that it failed.
  String failure(ForkApiException error, {String? fallback}) {
    if (error.isUnsentWrite) return neverSent;
    if (error.isUnauthorized) return signInAgain;
    if (error.isNetworkError) return _noConnection;
    if (error.errorCode == 'not_found') return _notFound;
    if (error.statusCode == 404) return _unsupported;

    final isRefusal = (error.statusCode ?? 0) >= 400 && (error.statusCode ?? 0) < 500;
    final message = isRefusal ? error.message : null;
    return message ?? fallback ?? _changeFailed;
  }
}
