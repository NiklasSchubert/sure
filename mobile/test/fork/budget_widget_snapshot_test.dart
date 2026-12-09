import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/budget_widget_snapshot.dart';
import 'package:sure_mobile/models/budget.dart';

import '../support/budget_fixtures.dart';

void main() {
  test('holds the whole budget and each category with a budget of its own', () {
    final budget = Budget.fromJson(budgetJson(actualCents: 9000, availableCents: 304091));
    final categories = [
      budgetCategoryJson(id: 'bc_food', categoryId: 'food', name: 'Food', budgetedCents: 40000, actualCents: 12000),
      budgetCategoryJson(id: 'bc_unbudgeted', categoryId: 'misc', name: 'Misc', actualCents: 500),
      budgetCategoryJson(
        id: 'bc_snacks',
        categoryId: 'snacks',
        name: 'Snacks',
        parentId: 'food',
        inheritsParent: true,
        displayBudgetedCents: 40000,
        actualCents: 300,
      ),
    ].map(BudgetCategory.fromJson).toList();

    final snapshot = budgetWidgetSnapshot(budget: budget, categories: categories);

    expect(snapshot, {
      'currency': 'USD',
      'startDate': '2026-10-01',
      'endDate': '2026-10-31',
      'lines': [
        {'id': budgetWidgetTotalLineId, 'name': 'Total', 'spentCents': 9000, 'availableCents': 304091},
        {'id': 'food', 'name': 'Food', 'spentCents': 12000, 'availableCents': 28000},
      ],
    });
  });
}
