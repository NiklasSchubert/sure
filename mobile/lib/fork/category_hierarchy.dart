import '../models/category.dart' as models;

/// Top-level categories by name, each followed by its subcategories. A
/// subcategory whose parent is not in [categories] is listed among the
/// top-level ones instead of being dropped.
List<models.Category> orderedByHierarchy(List<models.Category> categories) {
  final byName = [...categories]
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  return [
    for (final category in byName)
      if (!hasParentIn(categories, category)) ...[
        category,
        ...byName.where((c) => c.id != category.id && c.parent?.id == category.id),
      ],
  ];
}

bool hasParentIn(List<models.Category> categories, models.Category category) {
  final parentId = category.parent?.id;
  return parentId != null && categories.any((c) => c.id == parentId);
}
