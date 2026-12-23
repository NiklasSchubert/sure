import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';

class BudgetRolloverService {
  final ForkApiClient _api;

  BudgetRolloverService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// Also applies to the later months of the same budget.
  ///
  /// @throws [ForkApiException]
  Future<void> setEnabled(
    bool enabled, {
    required String accessToken,
    required String budgetCategoryId,
  }) async {
    await _api.patch(
      '/api/v1/budget_categories/${Uri.encodeComponent(budgetCategoryId)}/rollover',
      accessToken: accessToken,
      body: {'enabled': enabled},
    );
  }
}
