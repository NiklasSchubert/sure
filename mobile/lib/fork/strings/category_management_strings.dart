import '../api/fork_api_client.dart';
import 'feature_strings.dart';

class CategoryManagementStrings extends FeatureStrings {
  const CategoryManagementStrings(super.locale);
  CategoryManagementStrings.of(super.context) : super.of();

  String get title => text(en: 'Categories', de: 'Kategorien');
  String get moreSubtitle => text(
        en: 'Create, edit and merge categories',
        de: 'Kategorien anlegen, bearbeiten und zusammenführen',
      );

  String get newCategory => text(en: 'New category', de: 'Neue Kategorie');
  String get editCategory => text(en: 'Edit category', de: 'Kategorie bearbeiten');
  String get empty => text(en: 'No categories found', de: 'Keine Kategorien gefunden');
  String get offline => text(
        en: 'Offline, showing the last loaded list',
        de: 'Offline, zuletzt geladene Liste',
      );
  String get loadFailed => text(
        en: 'Could not load the categories',
        de: 'Die Kategorien konnten nicht geladen werden',
      );

  String get name => text(en: 'Name', de: 'Name');
  String get nameMissing => text(en: 'Enter a name', de: 'Gib einen Namen ein');
  String get color => text(en: 'Color', de: 'Farbe');
  String get colorFromParent => text(
        en: 'A subcategory takes the color of its parent category.',
        de: 'Eine Unterkategorie übernimmt die Farbe ihrer Oberkategorie.',
      );
  String get icon => text(en: 'Icon', de: 'Symbol');
  String get chooseIcon => text(en: 'Choose icon', de: 'Symbol wählen');
  String get iconFromName => text(en: 'Matches the name', de: 'Passend zum Namen');
  String get parent => text(en: 'Parent category', de: 'Oberkategorie');
  String get chooseParent => text(en: 'Choose parent category', de: 'Oberkategorie wählen');
  String get noParent => text(en: 'None', de: 'Keine');
  String get cannotHaveParent => text(
        en: 'A category with subcategories cannot have a parent category.',
        de: 'Eine Kategorie mit Unterkategorien kann keine Oberkategorie haben.',
      );

  String deleteQuestion(String name) => text(en: 'Delete "$name"?', de: '„$name“ löschen?');
  String affectedTransactions(int count) => text(
        en: count == 1 ? '1 transaction has this category.' : '$count transactions have this category.',
        de: count == 1
            ? '1 Transaktion hat diese Kategorie.'
            : '$count Transaktionen haben diese Kategorie.',
      );
  String get deletedWithCategory => text(
        en: 'Its budget amounts are deleted too.',
        de: 'Ihre Budgetbeträge werden mitgelöscht.',
      );
  String get subcategoriesMoveUp => text(
        en: 'Its subcategories stay and become top-level categories.',
        de: 'Ihre Unterkategorien bleiben und rücken auf die oberste Ebene.',
      );
  String get replacement => text(en: 'Replace with', de: 'Ersetzen durch');

  String get mergeCategories => text(en: 'Merge categories', de: 'Kategorien zusammenführen');
  String get selectSources => text(
        en: 'Select the categories to merge',
        de: 'Wähl die Kategorien zum Zusammenführen',
      );
  String selectedCount(int count) => text(en: '$count selected', de: '$count ausgewählt');
  String get chooseTarget => text(en: 'Choose target', de: 'Ziel wählen');
  String get noTarget => text(
        en: 'There is no category these can be merged into. Categories with subcategories need a top-level target.',
        de: 'Es gibt keine Kategorie, in die diese aufgehen können. Kategorien mit Unterkategorien brauchen ein Ziel auf der obersten Ebene.',
      );
  String mergeQuestion(String target) => text(
        en: 'Merge into "$target"?',
        de: 'In „$target“ zusammenführen?',
      );
  String get mergeExplanation => text(
        en: 'These categories are deleted. Their transactions, budget amounts and subcategories move to the target:',
        de: 'Diese Kategorien werden gelöscht. Ihre Transaktionen, Budgetbeträge und Unterkategorien wandern ins Ziel:',
      );
  String get merge => text(en: 'Merge', de: 'Zusammenführen');

  String get moreActions => text(en: 'More actions', de: 'Weitere Aktionen');
  String get addDefaults => text(en: 'Add default categories', de: 'Standardkategorien hinzufügen');
  String get defaultsAdded => text(
        en: 'Default categories added',
        de: 'Standardkategorien hinzugefügt',
      );
  String get lock => text(en: 'Lock category creation', de: 'Neue Kategorien sperren');
  String get unlock => text(en: 'Unlock category creation', de: 'Neue Kategorien erlauben');
  String get lockedNotice => text(
        en: 'Category creation is locked. Imports and bank syncs can still add categories.',
        de: 'Neue Kategorien sind gesperrt. Importe und Bank-Syncs können weiterhin Kategorien hinzufügen.',
      );

  String get deleteAll => text(en: 'Delete all', de: 'Alle löschen');
  String deleteAllQuestion(int count) => text(
        en: count == 1 ? 'Delete 1 category?' : 'Delete all $count categories?',
        de: count == 1 ? '1 Kategorie löschen?' : 'Alle $count Kategorien löschen?',
      );
  String get transactionsStay => text(
        en: 'All transactions stay, but become uncategorized.',
        de: 'Alle Transaktionen bleiben, sind danach aber nicht kategorisiert.',
      );
  String get budgetsGoToo => text(
        en: 'The budget amounts of these categories are deleted too.',
        de: 'Die Budgetbeträge dieser Kategorien werden mitgelöscht.',
      );
  String get cannotBeUndone => text(
        en: 'This cannot be undone.',
        de: 'Das lässt sich nicht rückgängig machen.',
      );
  String get allDeleted => text(en: 'All categories deleted', de: 'Alle Kategorien gelöscht');

  String get _actionFailed => text(
        en: 'Could not change the categories',
        de: 'Die Kategorien konnten nicht geändert werden',
      );
  String get _noConnection => text(
        en: 'No connection to the server',
        de: 'Keine Verbindung zum Server',
      );
  String get _unsupported => text(
        en: 'The server cannot change categories from the app yet',
        de: 'Der Server kann Kategorien noch nicht über die App ändern',
      );

  /// Of an action on the whole list. A server without it takes the last part of
  /// the address for a category that does not exist.
  String listActionFailure(ForkApiException error) =>
      error.statusCode == 404 ? _unsupported : failure(error);

  String failure(ForkApiException error) {
    if (error.isUnsentWrite) return neverSent;
    if (error.isUnauthorized) return signInAgain;
    if (error.isNetworkError) return _noConnection;

    // The endpoints name a missing category in JSON; a server without them has
    // no such route and answers without that code
    final isMissingRoute = error.statusCode == 404 && error.errorCode != 'not_found';
    if (isMissingRoute) return _unsupported;

    final isServerFault = (error.statusCode ?? 0) >= 500;
    return isServerFault ? _actionFailed : error.message ?? _actionFailed;
  }
}
