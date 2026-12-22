import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/budget_move_rules.dart';
import 'package:sure_mobile/models/budget.dart';

import '../support/budget_fixtures.dart';

void main() {
  final rules = BudgetMoveRules(octoberCategories().map(BudgetCategory.fromJson).toList());
  BudgetCategory line(String id) => rules.categories.firstWhere((c) => c.id == id);
  Iterable<String> ids(Iterable<BudgetCategory> categories) => categories.map((c) => c.id);

  test('subcategories follow their parent', () {
    expect(ids(rules.categories), ['bc_food', 'bc_groceries', 'bc_restaurants', 'bc_gifts', 'bc_transport']);
  });

  test('a parent can only give what its subcategories do not hold', () {
    expect(rules.movableCents(line('bc_food')), 40000);
    expect(rules.movableCents(line('bc_groceries')), 40000);
    expect(rules.movableCents(line('bc_restaurants')), 0);
  });

  test('money comes from categories that have some', () {
    expect(ids(rules.sources), ['bc_food', 'bc_groceries', 'bc_transport']);
  });

  test('money never goes to the category itself, its parent or its subcategories', () {
    expect(ids(rules.targetsFor(line('bc_food'))), ['bc_gifts', 'bc_transport']);
    expect(ids(rules.targetsFor(line('bc_groceries'))), ['bc_restaurants', 'bc_gifts', 'bc_transport']);
  });

  test('a category without money can still receive some', () {
    expect(rules.canInvolve(line('bc_gifts')), isTrue);
  });

  test('a lone parent with its subcategory has nothing to move between', () {
    final family = BudgetMoveRules([
      for (final json in octoberCategories())
        if (['bc_food', 'bc_groceries'].contains(json['id'])) BudgetCategory.fromJson(json),
    ]);

    expect(family.sources, isEmpty);
    expect(family.categories.any(family.canInvolve), isFalse);
  });
}
