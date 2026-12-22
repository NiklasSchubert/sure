import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_merge.dart';
import 'package:sure_mobile/models/category.dart';

void main() {
  final food = Category(id: 'food', name: 'Food', subcategoriesCount: 1);
  final groceries = Category(id: 'groceries', name: 'Groceries', parent: food);
  final travel = Category(id: 'travel', name: 'Travel', subcategoriesCount: 1);
  final flights = Category(id: 'flights', name: 'Flights', parent: travel);
  final all = [food, groceries, travel, flights];

  List<String> targetIds(List<Category> sources) =>
      mergeTargetsFor(sources, all).map((c) => c.id).toList();

  test('a category without subcategories goes into any other', () {
    expect(targetIds([groceries]), ['food', 'travel', 'flights']);
  });

  test('a category with subcategories only goes into a top-level one', () {
    expect(targetIds([food]), ['travel']);
    expect(targetIds([food, flights]), ['travel']);
  });

  test('there may be no target left', () {
    expect(targetIds([food, travel]), isEmpty);
  });
}
