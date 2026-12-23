import 'package:flutter/material.dart';

import '../models/budget.dart';
import 'api/fork_api_client.dart';
import 'budget_amount_sheet.dart';
import 'budget_edit_service.dart';
import 'budget_failure.dart';
import 'budget_move_rules.dart';
import 'budget_rollover_service.dart';
import 'budget_rollover_switch.dart';
import 'strings/budget_strings.dart';

/// Asks for the budget's totals and saves them. [onChanged] is called whenever
/// the amounts shown may be out of date, even after the sheet was dismissed.
Future<void> editBudgetTotals(
  BuildContext context, {
  required Budget budget,
  required VoidCallback onChanged,
  required Future<String?> Function() accessToken,
  required BudgetEditService service,
}) {
  final strings = BudgetStrings.of(context);
  final messenger = ScaffoldMessenger.of(context);
  return showBudgetAmountSheet(
    context,
    title: strings.editBudget,
    currency: budget.currency,
    fields: [
      BudgetAmountField(label: strings.budgetedSpending, initialCents: budget.budgetedSpendingCents),
      BudgetAmountField(label: strings.expectedIncome, initialCents: budget.expectedIncomeCents),
    ],
    save: (amounts) => _save(strings, messenger, accessToken, onChanged, (token) {
      return service.updateBudget(
        accessToken: token,
        budgetId: budget.id,
        budgetedSpending: amounts[0],
        expectedIncome: amounts[1],
      );
    }),
  );
}

/// Asks for one category's budgeted amount and saves it. Offers to move money
/// instead when one of [categories] allows it, and has the rollover switch.
/// [onChanged] is called whenever the amounts shown may be out of date, even
/// after the sheet was dismissed.
Future<void> editBudgetCategoryAmount(
  BuildContext context, {
  required BudgetCategory budgetCategory,
  required List<BudgetCategory> categories,
  required VoidCallback onMoveMoney,
  required VoidCallback onChanged,
  required Future<String?> Function() accessToken,
  required BudgetEditService service,
  BudgetRolloverService? rolloverService,
}) {
  final strings = BudgetStrings.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final canMoveMoney = BudgetMoveRules(categories).canInvolve(budgetCategory);
  return showBudgetAmountSheet(
    context,
    title: strings.editCategoryBudget(budgetCategory.name),
    currency: budgetCategory.currency,
    fields: [
      BudgetAmountField(
        label: strings.budgetedSpending,
        initialCents: budgetCategory.budgetedSpendingCents,
      ),
    ],
    save: (amounts) => _save(strings, messenger, accessToken, onChanged, (token) {
      return service.updateBudgetCategory(
        accessToken: token,
        budgetCategoryId: budgetCategory.id,
        budgetedSpending: amounts[0],
      );
    }),
    setting: BudgetRolloverSwitch(
      budgetCategory: budgetCategory,
      accessToken: accessToken,
      onChanged: onChanged,
      service: rolloverService,
    ),
    action: canMoveMoney
        ? BudgetSheetAction(label: strings.moveMoney, onSelected: onMoveMoney)
        : null,
  );
}

/// Completes with why nothing was saved. Without a clear answer it tells the
/// user itself, as the sheet no longer has the current amounts.
Future<String?> _save(
  BudgetStrings strings,
  ScaffoldMessengerState messenger,
  Future<String?> Function() accessToken,
  VoidCallback onChanged,
  Future<void> Function(String token) write,
) async {
  final token = await accessToken();
  if (token == null) return strings.signInAgain;

  try {
    await write(token);
    onChanged();
    return null;
  } on ForkApiException catch (e) {
    if (!e.mayHaveChangedBudget) return _refusal(e, strings);
    onChanged();
    messenger.showSnackBar(SnackBar(content: Text(strings.noClearAnswer)));
    return null;
  }
}

String _refusal(ForkApiException error, BudgetStrings strings) {
  if (error.isUnsentWrite) return strings.neverSent;
  if (error.isUnauthorized) return strings.signInAgain;
  // The server answers a budget shared read-only as not found, like the web
  if (error.statusCode == 404) return strings.notEditable;
  return error.message ?? strings.saveFailed;
}
