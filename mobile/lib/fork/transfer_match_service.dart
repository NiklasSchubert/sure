import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/transaction.dart';
import '../services/api_config.dart';
import '../services/response_list_parser.dart';

class TransferMatchException implements Exception {
  // Null when the request never got a response (offline, timeout)
  final int? statusCode;
  final String? message;

  const TransferMatchException(this.statusCode, {this.message});

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => 'TransferMatchException($statusCode)';
}

/// An opposite transaction that could form a transfer with the one asked for.
class TransferCandidate {
  final String transactionId;
  final String name;
  final String accountName;
  final String date;
  final String amount;
  final int daysApart;
  final bool previouslyRejected;

  const TransferCandidate({
    required this.transactionId,
    required this.name,
    required this.accountName,
    required this.date,
    required this.amount,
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
      amount: transaction['amount']?.toString() ?? '',
      daysApart: (json['days_apart'] as num?)?.toInt() ?? 0,
      previouslyRejected: json['previously_rejected'] == true,
    );
  }
}

/// An account the missing side of a transfer can be booked in.
class TransferTargetAccount {
  final String id;
  final String name;

  const TransferTargetAccount({required this.id, required this.name});

  factory TransferTargetAccount.fromJson(Map<String, dynamic> json) {
    return TransferTargetAccount(
      id: json['id'].toString(),
      name: json['name']?.toString() ?? '',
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
  static const _timeout = Duration(seconds: 30);

  final http.Client _client;

  TransferMatchService({http.Client? client}) : _client = client ?? http.Client();

  /// @throws [TransferMatchException]
  Future<TransferMatchOptions> fetchOptions({
    required String accessToken,
    required String transactionId,
  }) async {
    final body = await _send(
      () => _client.get(_matchUri(transactionId), headers: _headers(accessToken)),
    );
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
  /// @throws [TransferMatchException]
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
  /// @throws [TransferMatchException]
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
  /// @throws [TransferMatchException]
  Future<Transaction> dismissHint({
    required String accessToken,
    required String transactionId,
  }) async {
    final body = await _send(
      () => _client.delete(_matchUri(transactionId), headers: _headers(accessToken)),
    );
    return Transaction.fromJson(body as Map<String, dynamic>);
  }

  /// Confirms the pending auto-match [transferId] of [transactionId] and
  /// returns the transaction as it is now.
  ///
  /// @throws [TransferMatchException]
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
  /// @throws [TransferMatchException]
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
    final body = await _send(
      () => _client.post(
        _matchUri(transactionId),
        headers: _headers(accessToken),
        body: jsonEncode({'transfer_match': match}),
      ),
    );
    return Transaction.fromJson(body as Map<String, dynamic>);
  }

  Future<Transaction> _fetchTransaction(String accessToken, String transactionId) async {
    final body = await _send(
      () => _client.get(
        Uri.parse('${ApiConfig.baseUrl}/api/v1/transactions/${Uri.encodeComponent(transactionId)}'),
        headers: _headers(accessToken),
      ),
    );
    return Transaction.fromJson(body as Map<String, dynamic>);
  }

  Future<void> _review(String accessToken, String transferId, String status) {
    return _send(
      () => _client.patch(
        Uri.parse('${ApiConfig.baseUrl}/api/v1/transfers/${Uri.encodeComponent(transferId)}'),
        headers: _headers(accessToken),
        body: jsonEncode({
          'transfer': {'status': status},
        }),
      ),
    );
  }

  Uri _matchUri(String transactionId) => Uri.parse(
        '${ApiConfig.baseUrl}/api/v1/transactions/${Uri.encodeComponent(transactionId)}/transfer_match',
      );

  Map<String, String> _headers(String accessToken) => {
        ...ApiConfig.getAuthHeaders(accessToken),
        'Content-Type': 'application/json',
      };

  /// Returns the decoded body, null when there is none.
  Future<Object?> _send(Future<http.Response> Function() request) async {
    final http.Response response;
    try {
      response = await request().timeout(_timeout);
    } on http.ClientException {
      throw const TransferMatchException(null);
    } on TimeoutException {
      throw const TransferMatchException(null);
    }

    final isSuccess = response.statusCode >= 200 && response.statusCode < 300;
    if (!isSuccess) {
      final message = extractErrorMessage(response.body, fallback: '');
      throw TransferMatchException(
        response.statusCode,
        message: message.isEmpty ? null : message,
      );
    }
    if (response.body.trim().isEmpty) return null;
    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw TransferMatchException(response.statusCode);
    }
  }
}
