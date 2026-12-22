import 'feature_strings.dart';

class CategoryStrings extends FeatureStrings {
  const CategoryStrings(super.locale);
  CategoryStrings.of(super.context) : super.of();

  String get searchCategories => text(en: 'Search categories', de: 'Kategorien suchen');
  String get includeSubcategories => text(
        en: 'Include subcategories',
        de: 'Unterkategorien einschließen',
      );
  String get changeFailed => text(
        en: 'Could not change the category',
        de: 'Die Kategorie konnte nicht geändert werden',
      );
}
