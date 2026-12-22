import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';

enum MarkRecurringOutcome { created, alreadyRecurring, transactionNotFound, unsupportedByServer }

class RecurringService {
  static const _path = '/api/v1/recurring_transactions';

  final ForkApiClient _api;

  RecurringService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// @throws [ForkApiException]
  Future<List<Map<String, dynamic>>> fetchAll({required String accessToken}) {
    return _api.getAllPages(_path, accessToken: accessToken, key: 'recurring_transactions');
  }

  /// @throws [ForkApiException]
  Future<Map<String, dynamic>> setStatus({
    required String accessToken,
    required String id,
    required String status,
  }) async {
    final updated = await _api.patch(
      '$_path/${Uri.encodeComponent(id)}',
      accessToken: accessToken,
      body: {
        'recurring_transaction': {'status': status},
      },
    );
    if (updated is! Map) throw const ForkApiException(200);
    return updated.cast<String, dynamic>();
  }

  /// @throws [ForkApiException]
  Future<void> delete({required String accessToken, required String id}) async {
    await _api.delete('$_path/${Uri.encodeComponent(id)}', accessToken: accessToken);
  }

  /// @throws [ForkApiException] for anything but 201, 404 and 409
  Future<MarkRecurringOutcome> markAsRecurring({
    required String accessToken,
    required String transactionId,
  }) async {
    final path = '/api/v1/transactions/${Uri.encodeComponent(transactionId)}/mark_as_recurring';
    try {
      await _api.post(path, accessToken: accessToken);
      return MarkRecurringOutcome.created;
    } on ForkApiException catch (e) {
      return switch (e.statusCode) {
        409 => MarkRecurringOutcome.alreadyRecurring,
        // The endpoint names a missing transaction in JSON; a server without
        // the endpoint has no such route and answers without that code
        404 when e.errorCode == 'not_found' => MarkRecurringOutcome.transactionNotFound,
        404 => MarkRecurringOutcome.unsupportedByServer,
        _ => throw e,
      };
    }
  }
}
