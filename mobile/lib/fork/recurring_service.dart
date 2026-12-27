import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';

enum MarkRecurringOutcome { created, alreadyRecurring, transactionNotFound, unsupportedByServer }

class RecurringService {
  static const _path = '/api/v1/recurring_transactions';
  static const _billsPath = '/api/v1/declared_bills';
  static const _detectionPath = '/api/v1/recurring_detection';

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
    return _bill(
      await _api.patch(
        '$_path/${Uri.encodeComponent(id)}',
        accessToken: accessToken,
        body: {
          'recurring_transaction': {'status': status},
        },
      ),
    );
  }

  /// Whether the family uses recurring transactions. Null when the server does
  /// not say, as an older one.
  Future<bool?> fetchIsEnabled({required String accessToken}) async {
    try {
      return _enabledIn(await _api.get(_detectionPath, accessToken: accessToken));
    } on ForkApiException {
      return null;
    }
  }

  /// @throws [ForkApiException]
  Future<void> setEnabled(bool isEnabled, {required String accessToken}) async {
    await _api.patch(_detectionPath, accessToken: accessToken, body: {'enabled': isEnabled});
  }

  static bool? _enabledIn(Object? body) {
    final isEnabled = body is Map ? body['enabled'] : null;
    return isEnabled is bool ? isEnabled : null;
  }

  /// Looks for patterns now and returns how many there are.
  ///
  /// @throws [ForkApiException]
  Future<int> detectPatterns({required String accessToken}) =>
      _postForCount('$_detectionPath/identify', 'identified_count', accessToken: accessToken);

  /// Pauses the series that stopped occurring and returns how many those were.
  ///
  /// @throws [ForkApiException]
  Future<int> cleanUp({required String accessToken}) =>
      _postForCount('$_detectionPath/cleanup', 'cleaned_up_count', accessToken: accessToken);

  Future<int> _postForCount(String path, String key, {required String accessToken}) async {
    final body = await _api.post(path, accessToken: accessToken);
    final count = body is Map ? body[key] : null;
    if (count is! int) throw const ForkApiException(200);
    return count;
  }

  /// A series with everything its edit form needs.
  ///
  /// @throws [ForkApiException]
  Future<Map<String, dynamic>> fetchBill({required String accessToken, required String id}) async {
    return _bill(await _api.get(_billPath(id), accessToken: accessToken));
  }

  /// @throws [ForkApiException]
  Future<Map<String, dynamic>> createBill({
    required String accessToken,
    required Map<String, Object?> fields,
  }) async {
    return _bill(
      await _api.post(_billsPath, accessToken: accessToken, body: {'declared_bill': fields}),
    );
  }

  /// The bill an earlier [createBill] with these [fields] saved although its
  /// answer got lost, or null when it saved nothing.
  ///
  /// @throws [ForkApiException]
  Future<Map<String, dynamic>?> findCreatedBill({
    required String accessToken,
    required Map<String, Object?> fields,
  }) async {
    bool matches(Map<String, dynamic> series) {
      final account = series['account'];
      return series['manual'] == true &&
          series['name'] == fields['name'] &&
          series['currency'] == (fields['currency'] ?? series['currency']) &&
          series['anchor_date'] == fields['first_due_on'] &&
          (series['bill_type'] == 'income') == fields['is_income'] &&
          (account is Map ? account['id'] : null) == fields['account_id'];
    }

    final candidates = (await fetchAll(accessToken: accessToken)).where(matches);
    for (final candidate in candidates) {
      // Only the single bill carries its exact amount
      final bill = await fetchBill(accessToken: accessToken, id: '${candidate['id']}');
      if (_magnitude(bill['amount_decimal']) == _magnitude(fields['amount'])) return bill;
    }
    return null;
  }

  /// "-950.50" and "950.5" are the same amount of money going either way.
  static String _magnitude(Object? decimal) =>
      '$decimal'.replaceFirst('-', '').replaceFirst(RegExp(r'\.0*$|(?<=\.\d*[1-9])0+$'), '');

  /// Changes only the given [fields].
  ///
  /// @throws [ForkApiException]
  Future<Map<String, dynamic>> updateBill({
    required String accessToken,
    required String id,
    required Map<String, Object?> fields,
  }) async {
    return _bill(
      await _api.patch(_billPath(id), accessToken: accessToken, body: {'declared_bill': fields}),
    );
  }

  /// @throws [ForkApiException]
  Future<void> delete({required String accessToken, required String id}) async {
    try {
      await _api.delete(_billPath(id), accessToken: accessToken);
    } on ForkApiException catch (e) {
      if (!lacksBillEndpoint(e)) rethrow;
      // This one deletes a detected series for good, so detection brings it back
      await _api.delete('$_path/${Uri.encodeComponent(id)}', accessToken: accessToken);
    }
  }

  /// Whether the server is too old to create and edit bills. It names a
  /// missing bill in JSON, while a missing route answers without that code.
  static bool lacksBillEndpoint(ForkApiException error) =>
      error.statusCode == 404 && error.errorCode != 'record_not_found';

  static String _billPath(String id) => '$_billsPath/${Uri.encodeComponent(id)}';

  static Map<String, dynamic> _bill(Object? body) {
    if (body is! Map) throw const ForkApiException(200);
    return body.cast<String, dynamic>();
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
