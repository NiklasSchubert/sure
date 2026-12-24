import 'feature_strings.dart';

class CategoryStrings extends FeatureStrings {
  const CategoryStrings(super.locale);
  CategoryStrings.of(super.context) : super.of();

  String get chooseCategory => text(en: 'Choose category', de: 'Kategorie wählen');
  String get searchCategories => text(en: 'Search categories', de: 'Kategorien suchen');
  String get newTile => text(en: 'New', de: 'Neu');
  String get nothingFound => text(en: 'No categories found', de: 'Keine Kategorien gefunden');
  String get creationNeedsConnection => text(
        en: 'You need a connection to create a category.',
        de: 'Zum Anlegen einer Kategorie brauchst du eine Verbindung.',
      );
  String get includeSubcategories => text(
        en: 'Include subcategories',
        de: 'Unterkategorien einschließen',
      );
  String get changeFailed => text(
        en: 'Could not change the category',
        de: 'Die Kategorie konnte nicht geändert werden',
      );
}
