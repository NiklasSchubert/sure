import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';
import 'budget_money.dart';

class BudgetEditException implements Exception {
  // Null when the request never got a response (offline, timeout)
  final int? statusCode;
  final String? message;

  const BudgetEditException(this.statusCode, {this.message});

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => 'BudgetEditException($statusCode)';
}

/// Writes for the budgets API; [BudgetsService] stays read-only.
class BudgetEditService {
  final ForkApiClient _api;

  BudgetEditService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// Null leaves that amount unchanged.
  ///
  /// @throws [BudgetEditException]
  Future<void> updateBudget({
    required String accessToken,
    required String budgetId,
    BudgetMoney? budgetedSpending,
    BudgetMoney? expectedIncome,
  }) {
    return _put('/api/v1/budgets/${Uri.encodeComponent(budgetId)}', {
      'budget': {
        if (budgetedSpending != null) 'budgeted_spending': budgetedSpending.amount,
        if (expectedIncome != null) 'expected_income': expectedIncome.amount,
      },
    }, accessToken);
  }

  /// @throws [BudgetEditException]
  Future<void> updateBudgetCategory({
    required String accessToken,
    required String budgetCategoryId,
    required BudgetMoney budgetedSpending,
  }) {
    return _put('/api/v1/budget_categories/${Uri.encodeComponent(budgetCategoryId)}', {
      'budget_category': {'budgeted_spending': budgetedSpending.amount},
    }, accessToken);
  }

  Future<void> _put(String path, Map<String, dynamic> body, String accessToken) async {
    try {
      await _api.put(path, accessToken: accessToken, body: body);
    } on ForkApiException catch (e) {
      throw BudgetEditException(e.statusCode, message: e.message);
    }
  }
}
