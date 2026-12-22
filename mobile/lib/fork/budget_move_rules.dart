import '../models/budget.dart';

/// Which moves between the categories of one budget the server accepts.
class BudgetMoveRules {
  /// Subcategories follow their parent.
  final List<BudgetCategory> categories;

  BudgetMoveRules(List<BudgetCategory> categories)
      : categories = [
          for (final group in BudgetCategoryGroup.build(categories)) ...[group.parent, ...group.children],
        ];

  /// A parent's budget contains those of its subcategories, which it cannot
  /// give away.
  int movableCents(BudgetCategory category) {
    final heldBySubcategories = categories
        .where((c) => c.parentCategoryId == category.category.id)
        .fold(0, (sum, c) => sum + (c.budgetedSpendingCents ?? 0));
    final movable = (category.budgetedSpendingCents ?? 0) - heldBySubcategories;
    return movable < 0 ? 0 : movable;
  }

  List<BudgetCategory> get sources =>
      categories.where((c) => movableCents(c) > 0 && targetsFor(c).isNotEmpty).toList();

  List<BudgetCategory> targetsFor(BudgetCategory source) =>
      categories.where((target) => _areSeparate(source, target)).toList();

  bool canInvolve(BudgetCategory category) =>
      sources.any((source) => source.id == category.id || _areSeparate(source, category));

  /// Money moved between a parent and its own subcategory would be derived
  /// away again.
  static bool _areSeparate(BudgetCategory a, BudgetCategory b) =>
      a.id != b.id && a.parentCategoryId != b.category.id && b.parentCategoryId != a.category.id;
}
