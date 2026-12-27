import 'package:http/http.dart' as http;

import '../models/transaction.dart';
import '../services/response_list_parser.dart';
import 'api/fork_api_client.dart';

/// One of the two transactions of a transfer, or one of its fees.
class TransferSide {
  final String id;
  final String name;
  final String date;
  final String accountId;
  final String accountName;

  /// In the server's minor units and sign: positive is money going out.
  final int amountCents;
  final String currency;

  const TransferSide({
    required this.id,
    required this.name,
    required this.date,
    required this.accountId,
    required this.accountName,
    required this.amountCents,
    required this.currency,
  });

  factory TransferSide.fromJson(Map<String, dynamic> json) {
    final account = json['account'];
    final amountCents = json['amount_cents'];
    return TransferSide(
      id: json['id'].toString(),
      name: json['name']?.toString() ?? '',
      date: json['date']?.toString() ?? '',
      accountId: account is Map ? account['id']?.toString() ?? '' : '',
      accountName: account is Map ? account['name']?.toString() ?? '' : '',
      amountCents: amountCents is int ? amountCents : 0,
      currency: json['currency']?.toString() ?? '',
    );
  }
}

/// A transfer with what the user may do with it.
class TransferDetails {
  final String id;
  final String? notes;

  /// Null when its account is not shared with the user, as for [inflow].
  final TransferSide? outflow;
  final TransferSide? inflow;
  final List<TransferSide> fees;

  /// Budgets leave out most transfers, and those take no category.
  final bool takesCategory;
  final String? categoryId;
  final String? categoryName;
  final List<String> tagIds;

  /// Whether the user may choose if it counts as an investment contribution.
  final bool isContributionSwitchable;
  final bool isInvestmentContribution;
  final bool canUpdate;
  final bool canUpdateTags;
  final bool canRemove;
  final bool canMarkAsRecurring;

  /// Both sides and the fees, as the transaction list shows them.
  final List<Transaction> transactions;

  const TransferDetails({
    required this.id,
    required this.notes,
    required this.outflow,
    required this.inflow,
    required this.fees,
    required this.takesCategory,
    required this.categoryId,
    required this.categoryName,
    required this.tagIds,
    required this.isContributionSwitchable,
    required this.isInvestmentContribution,
    required this.canUpdate,
    required this.canUpdateTags,
    required this.canRemove,
    required this.canMarkAsRecurring,
    required this.transactions,
  });

  factory TransferDetails.fromJson(Map<String, dynamic> json) {
    final category = json['category'];
    return TransferDetails(
      id: json['id'].toString(),
      notes: json['notes']?.toString(),
      outflow: _side(json['outflow_transaction']),
      inflow: _side(json['inflow_transaction']),
      fees: extractJsonObjectList(json, key: 'fee_transactions').map(TransferSide.fromJson).toList(),
      takesCategory: json['category_editable'] == true,
      categoryId: category is Map ? category['id']?.toString() : null,
      categoryName: category is Map ? category['name']?.toString() : null,
      tagIds: _ids(json['tag_ids']),
      isContributionSwitchable: json['investment_contribution_switchable'] == true,
      isInvestmentContribution: json['investment_contribution'] == true,
      canUpdate: json['can_update'] == true,
      canUpdateTags: json['can_update_tags'] == true,
      canRemove: json['can_remove'] == true,
      canMarkAsRecurring: json['can_mark_as_recurring'] == true,
      transactions: _transactions(json),
    );
  }

  Map<String, String> get tagNamesById => {
        for (final transaction in transactions)
          for (final (index, id) in transaction.tagIds.indexed)
            if (transaction.tagNames.elementAtOrNull(index) case final name?) id: name,
      };

  static TransferSide? _side(Object? json) =>
      json is Map<String, dynamic> ? TransferSide.fromJson(json) : null;
}

/// What is left of a removed transfer.
class TransferRemoval {
  final List<Transaction> transactions;
  final List<String> removedTransactionIds;

  const TransferRemoval({
    required this.transactions,
    required this.removedTransactionIds,
  });

  factory TransferRemoval.fromJson(Map<String, dynamic> json) => TransferRemoval(
        transactions: _transactions(json),
        removedTransactionIds: _ids(json['removed_transaction_ids']),
      );
}

List<Transaction> _transactions(Map<String, dynamic> json) =>
    extractJsonObjectList(json, key: 'transactions').map(Transaction.fromJson).toList();

List<String> _ids(Object? ids) => ids is List ? ids.whereType<String>().toList() : const [];

/// Creates, edits and removes transfers by the web's rules.
class TransferService {
  static const _path = '/api/v1/transfers';

  final ForkApiClient _api;

  TransferService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// Sending the same [fields] again, with their `idempotency_key`, answers
  /// with the transfer the first request made.
  ///
  /// @throws [ForkApiException]
  Future<TransferDetails> create({
    required String accessToken,
    required Map<String, Object?> fields,
  }) async {
    final body = await _api.post(_path, accessToken: accessToken, body: {'transfer': fields});
    return TransferDetails.fromJson(_object(body));
  }

  /// @throws [ForkApiException]
  Future<TransferDetails> fetchDetails({required String accessToken, required String id}) async {
    final body = await _api.get('${_transferPath(id)}/details', accessToken: accessToken);
    return TransferDetails.fromJson(_object(body));
  }

  /// Changes only the given [fields].
  ///
  /// @throws [ForkApiException]
  Future<TransferDetails> updateDetails({
    required String accessToken,
    required String id,
    required Map<String, Object?> fields,
  }) async {
    final body = await _api.patch(
      '${_transferPath(id)}/details',
      accessToken: accessToken,
      body: {'transfer': fields},
    );
    return TransferDetails.fromJson(_object(body));
  }

  /// Both transactions stay, the fees are deleted.
  ///
  /// @throws [ForkApiException]
  Future<TransferRemoval> remove({required String accessToken, required String id}) async {
    final body = await _api.delete(_transferPath(id), accessToken: accessToken);
    return TransferRemoval.fromJson(_object(body));
  }

  /// Returns false when a recurring transfer already stands for it.
  ///
  /// @throws [ForkApiException]
  Future<bool> markAsRecurring({required String accessToken, required String id}) async {
    try {
      await _api.post('${_transferPath(id)}/mark_as_recurring', accessToken: accessToken);
      return true;
    } on ForkApiException catch (e) {
      if (e.statusCode == 409) return false;
      rethrow;
    }
  }

  /// The rate of [date] as an exact decimal, or null when the server knows none.
  ///
  /// @throws [ForkApiException]
  Future<String?> findRate({
    required String accessToken,
    required String from,
    required String to,
    required String date,
  }) async {
    try {
      final body = await _api.get(
        '/api/v1/exchange_rate',
        accessToken: accessToken,
        query: {'from': from, 'to': to, 'date': date},
      );
      final rate = _object(body)['rate']?.toString() ?? '';
      if (double.tryParse(rate) == null) throw const ForkApiException(200);
      return rate;
    } on ForkApiException catch (e) {
      if (e.errorCode == rateUnavailable) return null;
      rethrow;
    }
  }

  /// The error code for currencies without a rate.
  static const rateUnavailable = 'exchange_rate_unavailable';

  /// Whether what the request names does not exist. A server without the
  /// endpoint also answers 404, but without this code.
  static bool isGone(ForkApiException error) =>
      error.statusCode == 404 && const {'record_not_found', 'not_found'}.contains(error.errorCode);

  static bool isUnsupported(ForkApiException error) => error.statusCode == 404 && !isGone(error);

  static String _transferPath(String id) => '$_path/${Uri.encodeComponent(id)}';

  static Map<String, dynamic> _object(Object? body) {
    if (body is! Map<String, dynamic>) throw const ForkApiException(200);
    return body;
  }
}
