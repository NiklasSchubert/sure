import '../api/fork_api_client.dart';
import 'feature_strings.dart';

class TagStrings extends FeatureStrings {
  const TagStrings(super.locale);
  TagStrings.of(super.context) : super.of();

  String get title => text(en: 'Tags', de: 'Tags');
  String get moreSubtitle => text(
        en: 'Create, edit and delete tags',
        de: 'Tags anlegen, bearbeiten und löschen',
      );

  String get newTag => text(en: 'New tag', de: 'Neuer Tag');
  String get editTag => text(en: 'Edit tag', de: 'Tag bearbeiten');
  String get search => text(en: 'Search tags', de: 'Tags durchsuchen');
  String get empty => text(en: 'No tags yet', de: 'Noch keine Tags vorhanden');
  String get noMatches => text(en: 'No tags found', de: 'Keine Tags gefunden');
  String get offline => text(
        en: 'Offline, showing the last loaded list',
        de: 'Offline, zuletzt geladene Liste',
      );
  String get loadFailed => text(
        en: 'Could not load the tags',
        de: 'Die Tags konnten nicht geladen werden',
      );

  String get name => text(en: 'Name', de: 'Name');
  String get nameMissing => text(en: 'Enter a name', de: 'Gib einen Namen ein');
  String get color => text(en: 'Color', de: 'Farbe');

  String deleteQuestion(String name) => text(en: 'Delete "$name"?', de: '„$name“ löschen?');
  String affectedTransactions(int count) => text(
        en: count == 1 ? '1 transaction has this tag.' : '$count transactions have this tag.',
        de: count == 1 ? '1 Transaktion hat diesen Tag.' : '$count Transaktionen haben diesen Tag.',
      );
  String get deletionExplanation => text(
        en: 'The tag is removed from transactions and everything else that has it, unless you choose another one to take its place.',
        de: 'Der Tag wird aus Transaktionen und anderen getaggten Elementen entfernt, wenn du keinen anderen an seine Stelle setzt.',
      );
  String get replacement => text(en: 'Replace with', de: 'Ersetzen durch');
  String get noReplacement => text(en: 'No other tag', de: 'Keinen anderen Tag');

  String get moreActions => text(en: 'More actions', de: 'Weitere Aktionen');
  String get deleteAll => text(en: 'Delete all', de: 'Alle löschen');
  String deleteAllQuestion(int count) => text(
        en: count == 1 ? 'Delete 1 tag?' : 'Delete all $count tags?',
        de: count == 1 ? '1 Tag löschen?' : 'Alle $count Tags löschen?',
      );
  String get taggedStay => text(
        en: 'All transactions and securities stay, but lose their tags.',
        de: 'Alle Transaktionen und Wertpapiere bleiben, verlieren aber ihre Tags.',
      );
  String get cannotBeUndone => text(
        en: 'This cannot be undone.',
        de: 'Das lässt sich nicht rückgängig machen.',
      );
  String get allDeleted => text(en: 'All tags deleted', de: 'Alle Tags gelöscht');
  String get _deleteAllUnsupported => text(
        en: 'The server cannot delete all tags from the app yet',
        de: 'Der Server kann noch nicht alle Tags über die App löschen',
      );

  /// A server without the action takes the last part of its address for a tag
  /// that does not exist.
  String deleteAllFailure(ForkApiException error) =>
      error.statusCode == 404 ? _deleteAllUnsupported : failure(error);

  String get _actionFailed => text(
        en: 'Could not change the tags',
        de: 'Die Tags konnten nicht geändert werden',
      );
  String get _noConnection => text(
        en: 'No connection to the server',
        de: 'Keine Verbindung zum Server',
      );
  String get _unsupported => text(
        en: 'The server cannot replace a tag from the app yet. You can delete it without a replacement.',
        de: 'Der Server kann Tags noch nicht über die App ersetzen. Ohne Ersatz kannst du den Tag löschen.',
      );

  String failure(ForkApiException error) {
    if (error.isUnsentWrite) return neverSent;
    if (error.isUnauthorized) return signInAgain;
    if (error.isNetworkError) return _noConnection;

    // The endpoints say in words that a tag is missing, a server without the
    // one for replacements has nothing to say
    final isMissingRoute = error.statusCode == 404 && error.message == null;
    if (isMissingRoute) return _unsupported;

    final isServerFault = (error.statusCode ?? 0) >= 500;
    return isServerFault ? _actionFailed : error.message ?? _actionFailed;
  }
}
