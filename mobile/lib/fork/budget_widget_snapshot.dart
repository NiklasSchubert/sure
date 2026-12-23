import 'package:intl/intl.dart';

import '../models/budget.dart';

/// The line a home screen widget shows until it is told otherwise.
const budgetWidgetTotalLineId = 'total';

/// What the home screen widgets show of a budget period: the whole budget
/// and each category with a budget of its own, in minor units. The widgets
/// work out days left and the daily allowance from the dates themselves.
///
/// Subcategories drawing on their parent's budget are left out: the API
/// reports nothing left for them on their own. The whole budget has no name
/// here: the widgets call it by their own, in the language they show.
Map<String, Object?> budgetWidgetSnapshot({
  required Budget budget,
  required List<BudgetCategory> categories,
}) {
  final isoDate = DateFormat('yyyy-MM-dd');
  final ownBudgets = categories.where((c) => c.isBudgeted && !c.inheritsParentBudget);

  return {
    'currency': budget.currency,
    'startDate': isoDate.format(budget.startDate),
    'endDate': isoDate.format(budget.endDate),
    'lines': [
      {
        'id': budgetWidgetTotalLineId,
        'spentCents': budget.actualSpendingCents ?? 0,
        'availableCents': budget.availableToSpendCents ?? 0,
      },
      for (final category in ownBudgets)
        {
          'id': category.category.id,
          'name': category.name,
          'spentCents': category.actualSpendingCents ?? 0,
          'availableCents': category.availableToSpendCents ?? 0,
        },
    ],
  };
}
