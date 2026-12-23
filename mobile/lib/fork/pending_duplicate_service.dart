import 'package:http/http.dart' as http;

import '../models/transaction.dart';
import '../services/response_list_parser.dart';
import 'api/fork_api_client.dart';

/// One of the two transactions of a merge.
class MergeSide {
  final String id;
  final String name;
  final String date;

  /// In the server's minor units and sign: positive is money going out.
  final int amountCents;
  final String currency;

  const MergeSide({
    required this.id,
    required this.name,
    required this.date,
    required this.amountCents,
    required this.currency,
  });

  factory MergeSide.fromJson(Map<String, dynamic> json) {
    final amountCents = json['amount_cents'];
    return MergeSide(
      id: json['id'].toString(),
      name: json['name']?.toString() ?? '',
      date: json['date']?.toString() ?? '',
      amountCents: amountCents is int ? amountCents : 0,
      currency: json['currency']?.toString() ?? '',
    );
  }
}

/// What a pending transaction can be merged with, with one page of candidates.
class PendingDuplicate {
  /// The pending transaction itself.
  final MergeSide pending;

  /// Merging deletes the transfer it belongs to.
  final bool isInTransfer;
  final bool canMerge;
  final bool canDismiss;
  final MergeSide? suggestion;
  final List<MergeSide> candidates;
  final int totalPages;

  const PendingDuplicate({
    required this.pending,
    required this.isInTransfer,
    required this.canMerge,
    required this.canDismiss,
    required this.suggestion,
    required this.candidates,
    required this.totalPages,
  });

  /// @throws [ForkApiException] when the pending transaction is missing in it
  factory PendingDuplicate.fromJson(Map<String, dynamic> json) {
    final pending = json['transaction'];
    if (pending is! Map<String, dynamic>) throw const ForkApiException(200);
    final suggestion = json['suggestion'];
    final pagination = json['pagination'];
    final totalPages = pagination is Map ? pagination['total_pages'] : null;
    return PendingDuplicate(
      pending: MergeSide.fromJson(pending),
      isInTransfer: json['in_transfer'] == true,
      canMerge: json['can_merge'] == true,
      canDismiss: json['can_dismiss'] == true,
      suggestion: suggestion is Map<String, dynamic> ? MergeSide.fromJson(suggestion) : null,
      candidates: extractJsonObjectList(json, key: 'candidates').map(MergeSide.fromJson).toList(),
      totalPages: totalPages is int ? totalPages : 1,
    );
  }
}

/// The web's "Possible duplicate" notice and its pending duplicate merger.
class PendingDuplicateService {
  final ForkApiClient _api;

  PendingDuplicateService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// @throws [ForkApiException]
  Future<PendingDuplicate> fetch({
    required String accessToken,
    required String transactionId,
    int page = 1,
  }) async {
    final body = await _api.get(
      _path(transactionId),
      accessToken: accessToken,
      query: {'page': '$page'},
    );
    return PendingDuplicate.fromJson(_object(body));
  }

  /// Deletes the pending transaction. Returns the booked one as it is now.
  ///
  /// @throws [ForkApiException]
  Future<Transaction> merge({
    required String accessToken,
    required String transactionId,
    required String bookedTransactionId,
  }) async {
    final body = await _api.post(
      _path(transactionId),
      accessToken: accessToken,
      body: {
        'pending_duplicate': {'posted_transaction_id': bookedTransactionId},
      },
    );
    return Transaction.fromJson(_object(body));
  }

  /// Keeps both transactions. The suggestion does not come back.
  ///
  /// @throws [ForkApiException]
  Future<void> dismiss({required String accessToken, required String transactionId}) =>
      _api.delete(_path(transactionId), accessToken: accessToken);

  /// Whether the pending transaction no longer exists. A server without the
  /// endpoint also answers 404, but without this code.
  static bool isGone(ForkApiException error) =>
      error.statusCode == 404 && error.errorCode == 'not_found';

  static bool isUnsupported(ForkApiException error) => error.statusCode == 404 && !isGone(error);

  static String _path(String transactionId) =>
      '/api/v1/transactions/${Uri.encodeComponent(transactionId)}/pending_duplicate';

  static Map<String, dynamic> _object(Object? body) {
    if (body is! Map<String, dynamic>) throw const ForkApiException(200);
    return body;
  }
}
