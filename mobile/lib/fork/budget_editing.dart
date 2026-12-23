import 'package:flutter/material.dart';

import '../models/budget.dart';
import 'budget_amount_sheet.dart';
import 'budget_edit_service.dart';
import 'budget_move_rules.dart';
import 'budget_rollover_service.dart';
import 'budget_rollover_switch.dart';
import 'strings/budget_strings.dart';

/// Asks for the budget's totals and saves them. True once saved.
Future<bool> editBudgetTotals(
  BuildContext context, {
  required Budget budget,
  required Future<String?> Function() accessToken,
  required BudgetEditService service,
}) async {
  final strings = BudgetStrings.of(context);
  final amounts = await showBudgetAmountSheet(
    context,
    title: strings.editBudget,
    currency: budget.currency,
    fields: [
      BudgetAmountField(label: strings.budgetedSpending, initialCents: budget.budgetedSpendingCents),
      BudgetAmountField(label: strings.expectedIncome, initialCents: budget.expectedIncomeCents),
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
/// Offers to move money instead when one of [categories] allows it, and has the
/// rollover switch, which calls [onRolloverChanged].
Future<bool> editBudgetCategoryAmount(
  BuildContext context, {
  required BudgetCategory budgetCategory,
  required List<BudgetCategory> categories,
  required VoidCallback onMoveMoney,
  required VoidCallback onRolloverChanged,
  required Future<String?> Function() accessToken,
  required BudgetEditService service,
  BudgetRolloverService? rolloverService,
}) async {
  final strings = BudgetStrings.of(context);
  final canMoveMoney = BudgetMoveRules(categories).canInvolve(budgetCategory);
  final amounts = await showBudgetAmountSheet(
    context,
    title: strings.editCategoryBudget(budgetCategory.name),
    currency: budgetCategory.currency,
    fields: [
      BudgetAmountField(
        label: strings.budgetedSpending,
        initialCents: budgetCategory.budgetedSpendingCents,
      ),
    ],
    setting: BudgetRolloverSwitch(
      budgetCategory: budgetCategory,
      accessToken: accessToken,
      onChanged: onRolloverChanged,
      service: rolloverService,
    ),
    action: canMoveMoney
        ? BudgetSheetAction(label: strings.moveMoney, onSelected: onMoveMoney)
        : null,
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
  final strings = BudgetStrings.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final token = await accessToken();
  if (token == null) {
    messenger.showSnackBar(SnackBar(content: Text(strings.signInAgain)));
    return false;
  }

  try {
    await write(token);
    return true;
  } on BudgetEditException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(_failureMessage(e, strings))));
    return false;
  }
}

String _failureMessage(BudgetEditException error, BudgetStrings strings) {
  if (error.isUnauthorized) return strings.signInAgain;
  // The server answers a budget shared read-only as not found, like the web
  if (error.statusCode == 404) return strings.notEditable;
  return error.message ?? strings.saveFailed;
}
