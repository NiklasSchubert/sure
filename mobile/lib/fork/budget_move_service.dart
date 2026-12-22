import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';

class BudgetMoveService {
  final ForkApiClient _api;

  BudgetMoveService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// [amount] is in major units with a decimal point. The ids are those of
  /// the budget's category lines, not of the categories.
  ///
  /// @throws [ForkApiException]
  Future<void> move({
    required String accessToken,
    required String budgetId,
    required String fromId,
    required String toId,
    required String amount,
  }) async {
    await _api.post(
      '/api/v1/budgets/${Uri.encodeComponent(budgetId)}/moves',
      accessToken: accessToken,
      body: {
        'budget_move': {'from_id': fromId, 'to_id': toId, 'amount': amount},
      },
    );
  }
}
