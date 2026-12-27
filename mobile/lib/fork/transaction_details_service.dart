import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';

/// What the web's drawer shows of a transaction beyond the transaction itself.
class TransactionDetails {
  final bool canUpdate;
  final bool isProtectedFromSync;

  /// Named as in the API.
  final List<String> lockedFields;
  final bool takesActivityLabel;
  final String? activityLabel;

  /// All there are to choose from.
  final List<String> activityLabels;

  const TransactionDetails({
    required this.canUpdate,
    required this.isProtectedFromSync,
    required this.lockedFields,
    required this.takesActivityLabel,
    required this.activityLabel,
    required this.activityLabels,
  });

  /// @throws [ForkApiException] when [body] is something else
  factory TransactionDetails.fromBody(Object? body) {
    if (body is! Map || body['protected_from_sync'] is! bool) throw const ForkApiException(200);
    return TransactionDetails(
      canUpdate: body['can_update'] == true,
      isProtectedFromSync: body['protected_from_sync'] == true,
      lockedFields: _texts(body['locked_fields']),
      takesActivityLabel: body['takes_activity_label'] == true,
      activityLabel: body['investment_activity_label']?.toString(),
      activityLabels: _texts(body['activity_labels']),
    );
  }

  static List<String> _texts(Object? list) =>
      list is List ? list.whereType<String>().toList() : const [];
}

class TransactionDetailsService {
  final ForkApiClient _api;

  TransactionDetailsService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// @throws [ForkApiException]
  Future<TransactionDetails> fetch({required String accessToken, required String id}) async =>
      TransactionDetails.fromBody(await _api.get(_pathOf(id), accessToken: accessToken));

  /// Lets the next bank sync overwrite what was edited.
  ///
  /// @throws [ForkApiException]
  Future<TransactionDetails> unlock({required String accessToken, required String id}) async =>
      TransactionDetails.fromBody(
        await _api.post('${_pathOf(id)}/unlock', accessToken: accessToken),
      );

  /// Null takes the label away.
  ///
  /// @throws [ForkApiException]
  Future<TransactionDetails> setActivityLabel(
    String? label, {
    required String accessToken,
    required String id,
  }) async =>
      TransactionDetails.fromBody(
        await _api.patch(
          _pathOf(id),
          accessToken: accessToken,
          body: {'investment_activity_label': label},
        ),
      );

  static String _pathOf(String id) => '/api/v1/transactions/${Uri.encodeComponent(id)}/details';
}
