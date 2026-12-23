import 'package:flutter/widgets.dart';

import '../models/account.dart';
import 'bank_sync_scope.dart';
import 'budgets_tab.dart';
import 'category_change_publisher.dart';
import 'insight.dart';
import 'recurring_screen.dart';
import 'strings/insight_strings.dart';
import 'transaction_filter.dart';
import 'transactions_tab_screen.dart';

typedef InsightLink = ({String label, Widget screen});

Future<void> openInsightLink(BuildContext context, InsightLink link) async {
  final route = BankSyncScope.route<void>(context, (_) => link.screen);
  Navigator.push(context, route);
  if (link.screen is! BudgetsTab) return;

  // The Budgets tab keeps what it loaded, and this copy may have changed it
  await route.completed;
  categoryRevision.value++;
}

/// Where the web's card links to (InsightsHelper#insight_action), or null when
/// the app has no such screen or the insight does not say enough.
InsightLink? insightLink(
  Insight insight, {
  required List<Account> accounts,
  required InsightStrings strings,
  required DateTime today,
}) {
  InsightLink? toAccount(String label) {
    final account = accounts.where((account) => account.id == insight.accountId).firstOrNull;
    return account == null ? null : (label: label, screen: TransactionsTabScreen(account: account));
  }

  InsightLink toTransactions(String label, TransactionFilter filter) =>
      (label: label, screen: TransactionsTabScreen(initialFilter: filter));

  final period = insight.period;
  final dates = period == null ? null : DateFilter(preset: DatePreset.custom, range: period);
  final categoryIds = {for (final category in insight.categories) category.id};
  final accountId = insight.accountId;

  switch (insight.type) {
    case 'spending_anomaly':
      final category = insight.categories.firstOrNull;
      if (category == null) return null;
      return toTransactions(
        strings.viewCategory(category.name),
        TransactionFilter(categoryIds: categoryIds),
      );
    case 'bank_fees':
      if (dates == null || accountId == null || categoryIds.isEmpty) return null;
      return toTransactions(
        strings.viewFees,
        TransactionFilter(
          date: dates,
          accountIds: {accountId},
          categoryIds: categoryIds,
          types: const {TransactionType.expense, TransactionType.income},
        ),
      );
    case 'savings_rate_change':
      if (dates == null) return null;
      return toTransactions(strings.viewMonths, TransactionFilter(date: dates));
    case 'idle_cash' || 'bill_not_covered':
      return toAccount(strings.goToAccount);
    case 'loan_payment_change':
      return toAccount(strings.viewLoan);
    case 'budget_at_risk' || 'budget_on_track':
      // The Budgets screen opens on the current period only
      final isCurrent = dates != null && dates.contains(today);
      return isCurrent ? (label: strings.viewBudget, screen: const BudgetsTab()) : null;
    case 'subscription_audit' || 'cash_flow_warning' || 'fixed_commitments_ratio':
      return (label: strings.reviewRecurring, screen: const RecurringScreen());
    default:
      return null;
  }
}
