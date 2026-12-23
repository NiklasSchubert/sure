import 'package:http/http.dart' as http;

import '../models/transaction.dart';
import '../services/response_list_parser.dart';
import 'api/fork_api_client.dart';

/// An opposite transaction that could form a transfer with the one asked for.
class TransferCandidate {
  final String transactionId;
  final String name;
  final String accountName;
  final String date;

  /// In the server's minor units and sign: positive is money going out.
  final int amountCents;
  final String currency;
  final int daysApart;
  final bool previouslyRejected;

  const TransferCandidate({
    required this.transactionId,
    required this.name,
    required this.accountName,
    required this.date,
    required this.amountCents,
    required this.currency,
    required this.daysApart,
    required this.previouslyRejected,
  });

  factory TransferCandidate.fromJson(Map<String, dynamic> json) {
    final transaction = json['transaction'] as Map<String, dynamic>;
    final account = transaction['account'] as Map<String, dynamic>?;
    return TransferCandidate(
      transactionId: transaction['id'].toString(),
      name: transaction['name']?.toString() ?? '',
      accountName: account?['name']?.toString() ?? '',
      date: transaction['date']?.toString() ?? '',
      amountCents: (transaction['amount_cents'] as num?)?.toInt() ?? 0,
      currency: transaction['currency']?.toString() ?? '',
      daysApart: (json['days_apart'] as num?)?.toInt() ?? 0,
      previouslyRejected: json['previously_rejected'] == true,
    );
  }
}

/// An account the missing side of a transfer can be booked in.
class TransferTargetAccount {
  final String id;
  final String name;
  final String? currency;

  const TransferTargetAccount({required this.id, required this.name, this.currency});

  factory TransferTargetAccount.fromJson(Map<String, dynamic> json) {
    return TransferTargetAccount(
      id: json['id'].toString(),
      name: json['name']?.toString() ?? '',
      currency: json['currency']?.toString(),
    );
  }
}

class TransferMatchOptions {
  final List<TransferCandidate> candidates;
  final List<TransferTargetAccount> accounts;

  const TransferMatchOptions({required this.candidates, required this.accounts});
}

/// The web's transfer hint, "Match transfer" dialog and auto-match review.
class TransferMatchService {
  final ForkApiClient _api;

  TransferMatchService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// @throws [ForkApiException]
  Future<TransferMatchOptions> fetchOptions({
    required String accessToken,
    required String transactionId,
  }) async {
    final body = await _api.get(_matchPath(transactionId), accessToken: accessToken);
    return TransferMatchOptions(
      candidates: extractJsonObjectList(body, key: 'candidates')
          .map(TransferCandidate.fromJson)
          .toList(),
      accounts: extractJsonObjectList(body, key: 'accounts')
          .map(TransferTargetAccount.fromJson)
          .toList(),
    );
  }

  /// Returns the transaction, now in a confirmed transfer.
  ///
  /// @throws [ForkApiException]
  Future<Transaction> matchWithTransaction({
    required String accessToken,
    required String transactionId,
    required String counterpartTransactionId,
  }) {
    return _match(accessToken, transactionId, {
      'counterpart_transaction_id': counterpartTransactionId,
    });
  }

  /// Books the other side in [targetAccountId]. Returns the transaction, now
  /// in a confirmed transfer.
  ///
  /// @throws [ForkApiException]
  Future<Transaction> matchToAccount({
    required String accessToken,
    required String transactionId,
    required String targetAccountId,
  }) {
    return _match(accessToken, transactionId, {'target_account_id': targetAccountId});
  }

  /// "Not a transfer": the pairs the hint offered are never suggested again.
  /// Returns the transaction without its hint.
  ///
  /// @throws [ForkApiException]
  Future<Transaction> dismissHint({
    required String accessToken,
    required String transactionId,
  }) async {
    return _transaction(
      await _api.delete(_matchPath(transactionId), accessToken: accessToken),
    );
  }

  /// Confirms the pending auto-match [transferId] of [transactionId] and
  /// returns the transaction as it is now.
  ///
  /// @throws [ForkApiException]
  Future<Transaction> confirmTransfer({
    required String accessToken,
    required String transferId,
    required String transactionId,
  }) async {
    await _review(accessToken, transferId, 'confirmed');
    return _fetchTransaction(accessToken, transactionId);
  }

  /// Rejects the pending auto-match [transferId] of [transactionId] for good
  /// and returns the transaction as it is now.
  ///
  /// @throws [ForkApiException]
  Future<Transaction> rejectTransfer({
    required String accessToken,
    required String transferId,
    required String transactionId,
  }) async {
    await _review(accessToken, transferId, 'rejected');
    return _fetchTransaction(accessToken, transactionId);
  }

  Future<Transaction> _match(
    String accessToken,
    String transactionId,
    Map<String, String> match,
  ) async {
    return _transaction(
      await _api.post(
        _matchPath(transactionId),
        accessToken: accessToken,
        body: {'transfer_match': match},
      ),
    );
  }

  Future<Transaction> _fetchTransaction(String accessToken, String transactionId) async {
    return _transaction(
      await _api.get(
        '/api/v1/transactions/${Uri.encodeComponent(transactionId)}',
        accessToken: accessToken,
      ),
    );
  }

  Future<void> _review(String accessToken, String transferId, String status) async {
    await _api.patch(
      '/api/v1/transfers/${Uri.encodeComponent(transferId)}',
      accessToken: accessToken,
      body: {
        'transfer': {'status': status},
      },
    );
  }

  static Transaction _transaction(Object? body) {
    if (body is! Map<String, dynamic>) throw const ForkApiException(200);
    return Transaction.fromJson(body);
  }

  static String _matchPath(String transactionId) =>
      '/api/v1/transactions/${Uri.encodeComponent(transactionId)}/transfer_match';
}
