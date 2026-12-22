import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';
import 'bills_payment.dart';

/// Why the server does not serve bills at all, whatever is asked of it.
enum BillsUnavailable {
  previewFeaturesOff,
  recurringOff,
  unsupportedByServer;

  static BillsUnavailable? from(ForkApiException error) => switch (error.errorCode) {
        'feature_disabled' => previewFeaturesOff,
        'recurring_disabled' => recurringOff,
        // The endpoint names a missing bill; a server without the endpoint has
        // no such route and answers without that code
        final code when error.statusCode == 404 && code != 'record_not_found' => unsupportedByServer,
        _ => null,
      };
}

/// Every change to a bill answers with the changed occurrence as raw JSON, and
/// every method throws [ForkApiException].
class BillsService {
  static const _path = '/api/v1/recurring_occurrences';
  static const _paymentsPath = '/api/v1/recurring_payments';
  static const _suggestionsPath = '/api/v1/recurring_suggestions';

  final ForkApiClient _api;

  BillsService({http.Client? client}) : _api = ForkApiClient(client: client);

  Future<List<Map<String, dynamic>>> fetchAll({required String accessToken}) {
    return _api.getAllPages(_path, accessToken: accessToken, key: 'recurring_occurrences');
  }

  /// The answer's `recorded_payment_id` undoes this when passed to [reopen].
  Future<Map<String, dynamic>> markPaid({required String accessToken, required String id}) async {
    return _changed(await _api.post(_action(id, 'mark_paid'), accessToken: accessToken));
  }

  Future<Map<String, dynamic>> skip({required String accessToken, required String id}) async {
    return _changed(await _api.post(_action(id, 'skip'), accessToken: accessToken));
  }

  /// Payments stay recorded, except for [discardPaymentId]. The amount stays
  /// fixed, unless [restoreAmount] lets it follow the bill again.
  Future<Map<String, dynamic>> reopen({
    required String accessToken,
    required String id,
    String? discardPaymentId,
    bool restoreAmount = false,
  }) async {
    final undone = {
      if (discardPaymentId != null) 'discard_payment_id': discardPaymentId,
      if (restoreAmount) 'restore_amount': true,
    };
    return _changed(
      await _api.post(
        _action(id, 'reopen'),
        accessToken: accessToken,
        body: undone.isEmpty ? null : undone,
      ),
    );
  }

  Future<Map<String, dynamic>> snooze({
    required String accessToken,
    required String id,
    required DateTime until,
  }) async {
    return _changed(
      await _api.patch(_action(id, 'snooze'), accessToken: accessToken, body: {'until': _day(until)}),
    );
  }

  /// [amount] is a plain decimal in major units, such as `12.5`.
  Future<Map<String, dynamic>> changeAmount({
    required String accessToken,
    required String id,
    required String amount,
  }) async {
    return _changed(
      await _api.patch(
        _action(id, 'override_amount'),
        accessToken: accessToken,
        body: {'amount': amount},
      ),
    );
  }

  /// Detected bills and income nobody reviewed yet.
  Future<List<Map<String, dynamic>>> fetchSuggestions({required String accessToken}) {
    return _api.getAllPages(_suggestionsPath, accessToken: accessToken, key: 'recurring_suggestions');
  }

  Future<void> confirmSuggestion({required String accessToken, required String id}) async {
    await _api.post('$_suggestionsPath/${Uri.encodeComponent(id)}/confirm', accessToken: accessToken);
  }

  Future<void> dismissSuggestion({required String accessToken, required String id}) async {
    await _api.post('$_suggestionsPath/${Uri.encodeComponent(id)}/dismiss', accessToken: accessToken);
  }

  /// The transactions that could pay the bill. A [query] searches all of them
  /// and leaves the ranked ones empty.
  Future<BillCandidates> fetchCandidates({
    required String accessToken,
    required String id,
    String query = '',
  }) async {
    final body = await _api.get(
      _action(id, 'payment_candidates'),
      accessToken: accessToken,
      query: {if (query.isNotEmpty) 'q': query},
    );
    if (body is! Map) throw const ForkApiException(200);

    List<BillTransaction> parse(Object? transactions) => [
          if (transactions is List)
            ...transactions.map(BillTransaction.tryParse).whereType<BillTransaction>(),
        ];
    return (ranked: parse(body['ranked']), others: parse(body['others']));
  }

  Future<Map<String, dynamic>> linkTransaction({
    required String accessToken,
    required String id,
    required String transactionId,
  }) async {
    return _changed(
      await _api.post(
        _action(id, 'payments'),
        accessToken: accessToken,
        body: {'transaction_id': transactionId},
      ),
    );
  }

  /// Records a payment without a transaction. [amount] is a plain decimal in
  /// major units of the bill's currency.
  Future<Map<String, dynamic>> recordPayment({
    required String accessToken,
    required String id,
    required String amount,
    required DateTime paidOn,
  }) async {
    return _changed(
      await _api.post(
        _action(id, 'payments'),
        accessToken: accessToken,
        body: {'amount': amount, 'paid_on': _day(paidOn)},
      ),
    );
  }

  Future<Map<String, dynamic>> unlinkPayment({
    required String accessToken,
    required String paymentId,
  }) async {
    return _changed(await _api.delete(_payment(paymentId), accessToken: accessToken));
  }

  Future<Map<String, dynamic>> confirmPayment({
    required String accessToken,
    required String paymentId,
  }) async {
    return _changed(await _api.post('${_payment(paymentId)}/confirm', accessToken: accessToken));
  }

  Future<Map<String, dynamic>> rejectPayment({
    required String accessToken,
    required String paymentId,
  }) async {
    return _changed(await _api.post('${_payment(paymentId)}/reject', accessToken: accessToken));
  }

  static String _day(DateTime date) => date.toIso8601String().split('T').first;

  static String _payment(String id) => '$_paymentsPath/${Uri.encodeComponent(id)}';

  static String _action(String id, String action) => '$_path/${Uri.encodeComponent(id)}/$action';

  static Map<String, dynamic> _changed(Object? body) {
    if (body is! Map) throw const ForkApiException(200);
    return body.cast<String, dynamic>();
  }
}
