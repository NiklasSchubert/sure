import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_hierarchy.dart';
import 'package:sure_mobile/models/category.dart';

void main() {
  final food = Category(id: 'food', name: 'food');
  final travel = Category(id: 'travel', name: 'Travel');
  final groceries = Category(id: 'groceries', name: 'Groceries', parent: food);
  final bakery = Category(id: 'bakery', name: 'bakery', parent: food);

  List<String> orderedIds(List<Category> categories) =>
      orderedByHierarchy(categories).map((c) => c.id).toList();

  test('lists subcategories below their parent, all by name', () {
    expect(orderedIds([travel, groceries, bakery, food]), ['food', 'bakery', 'groceries', 'travel']);
  });

  test('keeps subcategories whose parent is not in the list', () {
    expect(orderedIds([travel, groceries]), ['groceries', 'travel']);
  });

  test('counts them as top-level, and only the others as subcategories', () {
    final orphan = Category(id: 'hotel', name: 'Hotel', parent: travel);
    final categories = [orphan, groceries, food, bakery];

    expect(topLevelCategories(categories).map((c) => c.id), ['food', 'hotel']);
    expect(subcategoriesOf(categories, food).map((c) => c.id), ['bakery', 'groceries']);
    expect(subcategoriesOf(categories, orphan), isEmpty);
  });
}
