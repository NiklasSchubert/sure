import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../services/api_config.dart';
import '../services/response_list_parser.dart';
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
  static const _timeout = Duration(seconds: 30);

  final http.Client _client;

  BudgetEditService({http.Client? client}) : _client = client ?? http.Client();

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
    final http.Response response;
    try {
      response = await _client
          .put(
            Uri.parse('${ApiConfig.baseUrl}$path'),
            headers: {
              ...ApiConfig.getAuthHeaders(accessToken),
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(_timeout);
    } on http.ClientException {
      throw const BudgetEditException(null);
    } on TimeoutException {
      throw const BudgetEditException(null);
    }

    if (response.statusCode == 200) return;
    final message = extractErrorMessage(response.body, fallback: '');
    throw BudgetEditException(response.statusCode, message: message.isEmpty ? null : message);
  }
}
