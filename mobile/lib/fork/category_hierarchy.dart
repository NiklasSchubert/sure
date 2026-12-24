import '../models/category.dart' as models;

/// Top-level categories by name, each followed by its subcategories.
List<models.Category> orderedByHierarchy(List<models.Category> categories) {
  return [
    for (final category in topLevelCategories(categories)) ...[
      category,
      ...subcategoriesOf(categories, category),
    ],
  ];
}

/// By name. A subcategory whose parent is not in [categories] is listed here
/// too instead of being dropped.
List<models.Category> topLevelCategories(List<models.Category> categories) =>
    _byName(categories.where((category) => !hasParentIn(categories, category)));

/// Those of [parent] by name.
List<models.Category> subcategoriesOf(
  List<models.Category> categories,
  models.Category parent,
) {
  return _byName(
    categories.where((category) => category.id != parent.id && category.parent?.id == parent.id),
  );
}

bool hasParentIn(List<models.Category> categories, models.Category category) {
  final parentId = category.parent?.id;
  return parentId != null && categories.any((c) => c.id == parentId);
}

List<models.Category> _byName(Iterable<models.Category> categories) =>
    [...categories]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
