import 'package:flutter/material.dart';

import '../models/budget.dart';
import 'budget_amount_sheet.dart';
import 'budget_edit_service.dart';
import 'fork_strings.dart';

/// Asks for the budget's totals and saves them. True once saved.
Future<bool> editBudgetTotals(
  BuildContext context, {
  required Budget budget,
  required Future<String?> Function() accessToken,
  required BudgetEditService service,
}) async {
  final amounts = await showBudgetAmountSheet(
    context,
    title: ForkStrings.editBudget,
    fields: [
      BudgetAmountField(label: ForkStrings.budgetedSpending, initialCents: budget.budgetedSpendingCents),
      BudgetAmountField(label: ForkStrings.expectedIncome, initialCents: budget.expectedIncomeCents),
    ],
  );
  if (amounts == null || !context.mounted) return false;

  return _save(context, accessToken, (token) {
    return service.updateBudget(
      accessToken: token,
      budgetId: budget.id,
      budgetedSpending: amounts[0],
      expectedIncome: amounts[1],
    );
  });
}

/// Asks for one category's budgeted amount and saves it. True once saved.
Future<bool> editBudgetCategoryAmount(
  BuildContext context, {
  required BudgetCategory budgetCategory,
  required Future<String?> Function() accessToken,
  required BudgetEditService service,
}) async {
  final amounts = await showBudgetAmountSheet(
    context,
    title: ForkStrings.editCategoryBudget(budgetCategory.name),
    fields: [
      BudgetAmountField(
        label: ForkStrings.budgetedSpending,
        initialCents: budgetCategory.budgetedSpendingCents,
      ),
    ],
  );
  if (amounts == null || !context.mounted) return false;

  return _save(context, accessToken, (token) {
    return service.updateBudgetCategory(
      accessToken: token,
      budgetCategoryId: budgetCategory.id,
      budgetedSpending: amounts[0],
    );
  });
}

Future<bool> _save(
  BuildContext context,
  Future<String?> Function() accessToken,
  Future<void> Function(String token) write,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final token = await accessToken();
  if (token == null) {
    messenger.showSnackBar(const SnackBar(content: Text(ForkStrings.signInAgain)));
    return false;
  }

  try {
    await write(token);
    return true;
  } on BudgetEditException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(_failureMessage(e))));
    return false;
  }
}

String _failureMessage(BudgetEditException error) {
  if (error.isUnauthorized) return ForkStrings.signInAgain;
  // The server answers a budget shared read-only as not found, like the web
  if (error.statusCode == 404) return ForkStrings.budgetNotEditable;
  return error.message ?? ForkStrings.budgetSaveFailed;
}
