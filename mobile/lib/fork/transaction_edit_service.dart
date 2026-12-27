import 'package:http/http.dart' as http;

import '../models/transaction.dart';
import '../services/response_list_parser.dart';
import 'api/fork_api_client.dart';

class TransactionEditService {
  final ForkApiClient _api;

  TransactionEditService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// @throws [ForkApiException]
  Future<Transaction> fetch({required String accessToken, required String id}) async =>
      _parse(await _api.get(_pathOf(id), accessToken: accessToken));

  /// @throws [ForkApiException]
  Future<Transaction> update({
    required String accessToken,
    required String id,
    required Map<String, Object?> changes,
  }) async {
    final updated = await _api.patch(
      _pathOf(id),
      accessToken: accessToken,
      body: {'transaction': changes},
    );
    return _parse(updated);
  }

  /// Sets what keeps the transaction out of budgets and reports.
  ///
  /// @throws [ForkApiException]
  Future<Transaction> updateReporting({
    required String accessToken,
    required String id,
    required Map<String, bool> changes,
  }) async =>
      _parse(await _api.patch('${_pathOf(id)}/reporting', accessToken: accessToken, body: changes));

  /// Gives all of [ids] what is in [changes], as far as the user may and each
  /// can take it. Returns how many were changed, and all as they are now.
  ///
  /// @throws [ForkApiException]
  Future<({int updatedCount, List<Transaction> transactions})> updateMany({
    required String accessToken,
    required List<String> ids,
    required Map<String, String> changes,
  }) async {
    final body = await _api.post(
      '/api/v1/transactions/bulk_update',
      accessToken: accessToken,
      body: {'transaction_ids': ids, ...changes},
    );
    final updatedCount = body is Map ? body['updated_count'] : null;
    if (updatedCount is! int) throw const ForkApiException(200);
    return (
      updatedCount: updatedCount,
      transactions: extractJsonObjectList(body, key: 'transactions').map(_parse).toList(),
    );
  }

  static String _pathOf(String id) => '/api/v1/transactions/${Uri.encodeComponent(id)}';

  static Transaction _parse(Object? body) {
    if (body is! Map || body['id'] == null) throw const ForkApiException(200);
    return Transaction.fromJson(body.cast<String, dynamic>());
  }
}
