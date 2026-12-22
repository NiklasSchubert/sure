import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../services/api_config.dart';
import '../../services/response_list_parser.dart';

class ForkApiException implements Exception {
  // Null when the request never got a response (offline, timeout)
  final int? statusCode;

  /// The server's `error`, for telling apart answers with the same status.
  final String? errorCode;

  /// What the server wrote for people to read. Null when it sent nothing but
  /// a code.
  final String? message;

  const ForkApiException(this.statusCode, {this.errorCode, this.message});

  factory ForkApiException.fromResponse(http.Response response) {
    final body = _tryDecode(response);
    if (body is! Map) return ForkApiException(response.statusCode);
    return ForkApiException(
      response.statusCode,
      errorCode: body['error']?.toString(),
      message: _readableMessage(body),
    );
  }

  bool get isUnauthorized => statusCode == 401;
  bool get isNetworkError => statusCode == null;

  static final _codePattern = RegExp(r'^[a-z0-9_]+$');

  static Object? _tryDecode(http.Response response) {
    try {
      return jsonDecode(response.body);
    } on FormatException {
      return null;
    }
  }

  static String? _readableMessage(Map<dynamic, dynamic> body) {
    // Either list says what exactly is wrong, beside a general `message` or `error`
    final reasons = _reasons(body['errors']) ?? _reasons(body['details']);
    if (reasons != null) return reasons;

    final message = body['message'];
    if (message is String && message.isNotEmpty) return message;

    // Rails' own error pages: {"status": 404, "error": "Not Found"}
    if (body['status'] is int) return null;

    // Some controllers, like tags, put the text itself into `error`
    final error = body['error'];
    final isText = error is String && error.isNotEmpty && !_codePattern.hasMatch(error);
    return isText ? error : null;
  }

  static String? _reasons(Object? entries) {
    if (entries is! List) return null;
    final reasons = [
      for (final entry in entries)
        if (entry is Map) entry['message'] else entry,
    ].whereType<String>().where((reason) => reason.isNotEmpty);
    return reasons.isEmpty ? null : reasons.join(', ');
  }

  @override
  String toString() => 'ForkApiException($statusCode, $errorCode)';
}

/// Requests to Sure's API for the fork's services. [path] starts with
/// `/api/v1`; escape ids in it with [Uri.encodeComponent].
///
/// A query value is a string, or a list of strings to repeat the key.
///
/// Every method throws [ForkApiException] unless the server answers with
/// success, and returns the decoded body, null when there is none.
class ForkApiClient {
  static const _maxPerPage = 100;
  static const _timeout = Duration(seconds: 30);

  final http.Client _client;

  ForkApiClient({http.Client? client}) : _client = client ?? http.Client();

  Future<Object?> get(
    String path, {
    required String accessToken,
    Map<String, dynamic> query = const {},
  }) {
    return _send(() => _client.get(_uri(path, query), headers: _headers(accessToken)));
  }

  Future<Object?> post(String path, {required String accessToken, Map<String, dynamic>? body}) {
    return _send(
      () => _client.post(_uri(path), headers: _headers(accessToken), body: _encode(body)),
    );
  }

  Future<Object?> patch(String path, {required String accessToken, Map<String, dynamic>? body}) {
    return _send(
      () => _client.patch(_uri(path), headers: _headers(accessToken), body: _encode(body)),
    );
  }

  Future<Object?> delete(
    String path, {
    required String accessToken,
    Map<String, dynamic> query = const {},
  }) {
    return _send(() => _client.delete(_uri(path, query), headers: _headers(accessToken)));
  }

  /// The objects under [key] from every page. An endpoint that answers with a
  /// plain array has only one page.
  Future<List<Map<String, dynamic>>> getAllPages(
    String path, {
    required String accessToken,
    required String key,
    Map<String, dynamic> query = const {},
  }) async {
    final all = <Map<String, dynamic>>[];
    var page = 1;
    var totalPages = 1;

    do {
      final body = await get(
        path,
        accessToken: accessToken,
        query: {...query, 'page': '$page', 'per_page': '$_maxPerPage'},
      );
      all.addAll(extractJsonObjectList(body, key: key));
      totalPages = _totalPages(body) ?? page;
      page++;
    } while (page <= totalPages);

    return all;
  }

  // Lists with their own key page in `pagination`, those under `data` in `meta`
  static int? _totalPages(Object? body) {
    if (body is! Map) return null;
    final paging = body['pagination'] ?? body['meta'];
    final totalPages = paging is Map ? paging['total_pages'] : null;
    return totalPages is int ? totalPages : null;
  }

  static Uri _uri(String path, [Map<String, dynamic> query = const {}]) {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    return query.isEmpty ? uri : uri.replace(queryParameters: query);
  }

  static Map<String, String> _headers(String accessToken) => {
        ...ApiConfig.getAuthHeaders(accessToken),
        'Content-Type': 'application/json',
      };

  static String? _encode(Map<String, dynamic>? body) => body == null ? null : jsonEncode(body);

  Future<Object?> _send(Future<http.Response> Function() request) async {
    final http.Response response;
    try {
      response = await request().timeout(_timeout);
    } on http.ClientException {
      throw const ForkApiException(null);
    } on IOException {
      // The http package lets TLS failures through as they are
      throw const ForkApiException(null);
    } on TimeoutException {
      throw const ForkApiException(null);
    }

    final isSuccess = response.statusCode >= 200 && response.statusCode < 300;
    if (!isSuccess) throw ForkApiException.fromResponse(response);
    if (response.bodyBytes.isEmpty) return null;

    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw ForkApiException(response.statusCode);
    }
  }
}
