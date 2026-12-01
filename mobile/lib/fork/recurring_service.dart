import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../services/api_config.dart';
import '../services/response_list_parser.dart';

class RecurringApiException implements Exception {
  // Null when the request never got a response (offline, timeout)
  final int? statusCode;
  final String? errorCode;

  const RecurringApiException(this.statusCode, {this.errorCode});

  bool get isUnauthorized => statusCode == 401;
  bool get isNetworkError => statusCode == null;

  @override
  String toString() => 'RecurringApiException($statusCode)';
}

enum MarkRecurringOutcome { created, alreadyRecurring, transactionNotFound, unsupportedByServer }

class RecurringService {
  static const _path = '/api/v1/recurring_transactions';
  static const _maxPerPage = 100;
  static const _timeout = Duration(seconds: 30);

  final http.Client _client;

  RecurringService({http.Client? client}) : _client = client ?? http.Client();

  /// @throws [RecurringApiException]
  Future<List<Map<String, dynamic>>> fetchAll({required String accessToken}) async {
    final all = <Map<String, dynamic>>[];
    var page = 1;
    var totalPages = 1;

    do {
      final query = {'page': '$page', 'per_page': '$_maxPerPage'};
      final body = await _send(
        () => _client.get(_uri(_path, query), headers: _headers(accessToken)),
      );
      all.addAll(extractJsonObjectList(body, key: 'recurring_transactions'));

      final pagination = body is Map ? body['pagination'] : null;
      final reportedPages = pagination is Map ? pagination['total_pages'] : null;
      totalPages = reportedPages is int ? reportedPages : page;
      page++;
    } while (page <= totalPages);

    return all;
  }

  /// @throws [RecurringApiException]
  Future<Map<String, dynamic>> setStatus({
    required String accessToken,
    required String id,
    required String status,
  }) async {
    final payload = jsonEncode({
      'recurring_transaction': {'status': status},
    });
    final body = await _send(
      () => _client.patch(
        _uri('$_path/${Uri.encodeComponent(id)}'),
        headers: _headers(accessToken),
        body: payload,
      ),
    );
    if (body is! Map) throw const RecurringApiException(200);
    return body.cast<String, dynamic>();
  }

  /// @throws [RecurringApiException]
  Future<void> delete({required String accessToken, required String id}) async {
    await _send(
      () => _client.delete(
        _uri('$_path/${Uri.encodeComponent(id)}'),
        headers: _headers(accessToken),
      ),
    );
  }

  /// @throws [RecurringApiException] for anything but 201, 404 and 409
  Future<MarkRecurringOutcome> markAsRecurring({
    required String accessToken,
    required String transactionId,
  }) async {
    final path = '/api/v1/transactions/${Uri.encodeComponent(transactionId)}/mark_as_recurring';
    try {
      await _send(() => _client.post(_uri(path), headers: _headers(accessToken)));
      return MarkRecurringOutcome.created;
    } on RecurringApiException catch (e) {
      return switch (e.statusCode) {
        409 => MarkRecurringOutcome.alreadyRecurring,
        // The homelab initializer answers a missing transaction with JSON;
        // a server without the initializer has no such route at all
        404 when e.errorCode == 'not_found' => MarkRecurringOutcome.transactionNotFound,
        404 => MarkRecurringOutcome.unsupportedByServer,
        _ => throw e,
      };
    }
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse('${ApiConfig.baseUrl}$path');
    return query == null ? base : base.replace(queryParameters: query);
  }

  Map<String, String> _headers(String accessToken) => {
        ...ApiConfig.getAuthHeaders(accessToken),
        'Content-Type': 'application/json',
      };

  static String? _errorCode(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map ? decoded['error']?.toString() : null;
    } on FormatException {
      return null;
    }
  }

  Future<dynamic> _send(Future<http.Response> Function() request) async {
    final http.Response response;
    try {
      response = await request().timeout(_timeout);
    } on http.ClientException {
      throw const RecurringApiException(null);
    } on TimeoutException {
      throw const RecurringApiException(null);
    }

    final isSuccess = response.statusCode >= 200 && response.statusCode < 300;
    if (!isSuccess) {
      throw RecurringApiException(response.statusCode, errorCode: _errorCode(response.body));
    }
    if (response.body.isEmpty) return null;

    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw RecurringApiException(response.statusCode);
    }
  }
}
