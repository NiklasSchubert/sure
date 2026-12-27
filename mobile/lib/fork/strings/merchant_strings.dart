import '../api/fork_api_client.dart';
import '../merchant_edit_service.dart';
import 'feature_strings.dart';

class MerchantStrings extends FeatureStrings {
  const MerchantStrings(super.locale);
  MerchantStrings.of(super.context) : super.of();

  String get title => text(en: 'Merchants', de: 'Händler');
  String get moreSubtitle => text(
        en: 'Create, edit and merge merchants',
        de: 'Händler anlegen, bearbeiten und zusammenführen',
      );

  String get chooseMerchant => text(en: 'Choose merchant', de: 'Händler wählen');
  String get search => text(en: 'Search merchants', de: 'Händler suchen');
  String get ownMerchants => text(en: 'Your merchants', de: 'Eigene Händler');
  String get providerMerchants => text(en: 'Provider merchants', de: 'Anbieter-Händler');
  String get newMerchant => text(en: 'New merchant', de: 'Neuer Händler');
  String get editMerchant => text(en: 'Edit merchant', de: 'Händler bearbeiten');
  String get empty => text(en: 'No merchants found', de: 'Keine Händler gefunden');
  String get offline => text(
        en: 'Offline, showing the last loaded list',
        de: 'Offline, zuletzt geladene Liste',
      );
  String get loadFailed => text(
        en: 'Could not load the merchants',
        de: 'Die Händler konnten nicht geladen werden',
      );

  String get name => text(en: 'Merchant name', de: 'Händlername');
  String get nameMissing => text(en: 'Enter a name', de: 'Gib einen Namen ein');
  String get website => text(en: 'Website (e.g., starbucks.com)', de: 'Website (z. B. starbucks.com)');
  String get websiteHint => text(
        en: "Enter the merchant's website to automatically display their logo",
        de: 'Gib die Website des Händlers ein, um dessen Logo automatisch anzuzeigen',
      );
  String get color => text(en: 'Color', de: 'Farbe');
  String get chooseLogo => text(en: 'Choose logo', de: 'Logo wählen');
  String get removeLogo => text(en: 'Remove logo', de: 'Logo entfernen');
  String get keepLogo => text(en: 'Undo', de: 'Rückgängig');
  String logoHint(int maxMegabytes) => text(
        en: 'JPEG, PNG or WebP, up to $maxMegabytes MB. Without one, the logo of the website is shown.',
        de: 'JPEG, PNG oder WebP bis $maxMegabytes MB. Ohne eigenes Logo wird das der Website '
            'angezeigt.',
      );
  String get logoWrongType => text(
        en: 'Choose a JPEG, PNG or WebP image',
        de: 'Wähl ein Bild als JPEG, PNG oder WebP',
      );
  String logoNotSaved(ForkApiException error) => text(
        en: 'The merchant was saved, but not its logo. ${failure(error)}',
        de: 'Der Händler wurde gespeichert, aber nicht sein Logo. ${failure(error)}',
      );
  String get _logosUnsupported => text(
        en: 'Your server cannot change logos from the app yet',
        de: 'Dein Server kann Logos noch nicht über die App ändern',
      );
  String get _unreadableFile => text(
        en: 'The image could not be read. Choose it again.',
        de: 'Das Bild konnte nicht gelesen werden. Wähl es noch einmal.',
      );
  String get providerHint => text(
        en: 'Your bank connections or the AI detected this merchant. A new name or website creates '
            'your own copy and moves your transactions to it. The color only applies to that copy.',
        de: 'Deine Bankverbindungen oder die KI haben diesen Händler erkannt. Mit einem neuen Namen '
            'oder einer neuen Website entsteht deine eigene Kopie, die deine Transaktionen übernimmt. '
            'Die Farbe gilt nur für diese Kopie.',
      );

  String deleteQuestion(String name) => text(en: 'Delete "$name"?', de: '„$name“ löschen?');
  String removeQuestion(String name) => text(en: 'Remove "$name"?', de: '„$name“ entfernen?');
  String get remove => text(en: 'Remove', de: 'Entfernen');
  String affectedTransactions(int count) => text(
        en: count == 1
            ? '1 transaction has this merchant.'
            : '$count transactions have this merchant.',
        de: count == 1
            ? '1 Transaktion hat diesen Händler.'
            : '$count Transaktionen haben diesen Händler.',
      );
  String get deleteExplanation => text(
        en: 'Its transactions stay, but without a merchant. Its bills and recurring transactions '
            'are deleted.',
        de: 'Die Transaktionen bleiben, aber ohne Händler. Seine Rechnungen und wiederkehrenden '
            'Transaktionen werden gelöscht.',
      );
  String get removeExplanation => text(
        en: 'Your transactions stay, but without a merchant. The merchant itself is not deleted.',
        de: 'Deine Transaktionen bleiben, aber ohne Händler. Der Händler selbst wird nicht gelöscht.',
      );

  String get mergeMerchants => text(en: 'Merge merchants', de: 'Händler zusammenführen');
  String get selectSources => text(
        en: 'Select the merchants to merge',
        de: 'Wähl die Händler zum Zusammenführen',
      );
  String selectedCount(int count) => text(en: '$count selected', de: '$count ausgewählt');
  String get chooseTarget => text(en: 'Choose target', de: 'Ziel wählen');
  String get chooseRemaining => text(en: 'Which merchant stays?', de: 'Welcher Händler bleibt?');
  String get noTarget => text(
        en: 'Leave at least one merchant unselected as the target',
        de: 'Lass mindestens einen Händler als Ziel übrig',
      );
  String mergeQuestion(String target) => text(
        en: 'Merge into "$target"?',
        de: 'In „$target“ zusammenführen?',
      );
  String get mergeExplanation => text(
        en: 'The target takes over the transactions, bills and rules of:',
        de: 'Das Ziel übernimmt die Transaktionen, Rechnungen und Regeln von:',
      );
  String get mergeDeletesOwn => text(
        en: 'Your own merchants among them are deleted.',
        de: 'Eigene Händler darunter werden gelöscht.',
      );
  String get merge => text(en: 'Merge', de: 'Zusammenführen');

  String get _actionFailed => text(
        en: 'Could not change the merchants',
        de: 'Die Händler konnten nicht geändert werden',
      );
  String get _noConnection => text(
        en: 'No connection to the server',
        de: 'Keine Verbindung zum Server',
      );
  String get _unsupported => text(
        en: 'The server cannot change merchants from the app yet',
        de: 'Der Server kann Händler noch nicht über die App ändern',
      );
  String get _notFound => text(
        en: 'This merchant no longer exists',
        de: 'Diesen Händler gibt es nicht mehr',
      );

  String failure(ForkApiException error) {
    if (error.isUnsentWrite) return neverSent;
    if (error.isUnauthorized) return signInAgain;
    if (error.isNetworkError) return _noConnection;
    if (error.errorCode == 'not_found') return _notFound;

    if (error.errorCode == MerchantEditService.logosUnsupported) return _logosUnsupported;
    if (error.errorCode == MerchantEditService.unreadableFile) return _unreadableFile;

    // A server without the endpoints has no such route, or takes the new
    // merchant for a CSV import that lacks its file
    final isUnsupported = error.statusCode == 404 || error.errorCode == 'missing_file';
    if (isUnsupported) return _unsupported;

    final isServerFault = (error.statusCode ?? 0) >= 500;
    return isServerFault ? _actionFailed : error.message ?? _actionFailed;
  }
}
