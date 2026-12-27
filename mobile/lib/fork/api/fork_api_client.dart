import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../services/api_config.dart';
import '../../services/response_list_parser.dart';
import '../app_language.dart';
import '../strings/server_texts.dart';
import 'connection_failure.dart';

class ForkApiException implements Exception {
  // Null when Sure never gave a response (offline, timeout, a gateway's 401)
  final int? statusCode;

  /// The server's `error`, for telling apart answers with the same status.
  final String? errorCode;

  /// What the server wrote for people to read. Null when it sent nothing but
  /// a code.
  final String? message;

  /// The request certainly did not reach the server, for lack of a connection.
  final bool wasNeverSent;

  /// A write that [wasNeverSent], so nothing was changed.
  final bool isUnsentWrite;

  const ForkApiException(this.statusCode, {this.errorCode, this.message})
      : wasNeverSent = false,
        isUnsentWrite = false;

  const ForkApiException.neverSent({required bool isWrite})
      : statusCode = null,
        errorCode = null,
        message = null,
        wasNeverSent = true,
        isUnsentWrite = isWrite;

  factory ForkApiException.fromResponse(http.Response response) {
    final body = _tryDecode(response);
    if (body is! Map) {
      // Sure says so in JSON, so this is a gateway in front of it
      final isFromGateway = response.statusCode == 401;
      return ForkApiException(isFromGateway ? null : response.statusCode);
    }
    return ForkApiException(
      response.statusCode,
      errorCode: body['error']?.toString(),
      message: serverMessage(appLocale, _readableMessage(body)),
    );
  }

  bool get isUnauthorized => statusCode == 401;

  /// The server has more or fewer records than the user agreed to delete.
  bool get isCountOutdated => errorCode == 'count_changed';
  bool get isNetworkError => statusCode == null;

  /// Whether a write that failed like this may have been carried out: it got
  /// no answer, a server or proxy gave up on it, or the answer is unreadable.
  bool get mayHaveSucceeded {
    final status = statusCode;
    if (status == null) return !wasNeverSent;
    return status >= 500 || (status >= 200 && status < 300);
  }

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

/// Lets the user stop an [ForkApiClient.upload] or [ForkApiClient.download].
class TransferCancellation {
  final _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!isCancelled) _cancelled.complete();
  }
}

/// The user stopped an upload or download. The server may have received all of
/// an upload before.
class TransferCancelledException implements Exception {
  const TransferCancelledException();
}

/// From 0 to 1. At 1 an upload still waits for the server's answer.
typedef TransferProgress = void Function(double progress);

class _UploadRequest extends http.MultipartRequest with http.Abortable {
  @override
  final Future<void> abortTrigger;
  final void Function(int sentBytes) onSent;

  _UploadRequest(super.method, super.url, {required this.abortTrigger, required this.onSent});

  @override
  http.ByteStream finalize() {
    var sentBytes = 0;
    return http.ByteStream(super.finalize().map((chunk) {
      sentBytes += chunk.length;
      onSent(sentBytes);
      return chunk;
    }));
  }
}

/// Requests to Sure's API for the fork's services. [path] starts with
/// `/api/v1`; escape ids in it with [Uri.encodeComponent].
///
/// A query value is a string, or a list of strings to repeat the key.
///
/// Every method throws [ForkApiException] unless the server answers with
/// success, and returns the decoded body, null when there is none.
///
/// Writes are answered in the app's language, so that people can read what the
/// server refuses. The server then formats amounts in that language too, and
/// the app reads numbers from some of those texts. So reads stay in English, and
/// in the answer to a write each `amount` with an `amount_decimal` beside it is
/// replaced by that exact number.
class ForkApiClient {
  static const _maxPerPage = 100;
  static const _timeout = Duration(seconds: 30);

  /// How long a file may take without any progress, or until the answer.
  static const _transferTimeout = Duration(seconds: 60);

  final http.Client _client;

  ForkApiClient({http.Client? client}) : _client = client ?? openHttpClient();

  Future<Object?> get(
    String path, {
    required String accessToken,
    Map<String, dynamic> query = const {},
  }) {
    return _send(() => _client.get(_uri(path, query), headers: _headers(accessToken)));
  }

  Future<Object?> post(String path, {required String accessToken, Map<String, dynamic>? body}) {
    return _write(
      () => _client.post(_uri(path), headers: _writeHeaders(accessToken), body: _encode(body)),
    );
  }

  Future<Object?> put(String path, {required String accessToken, Map<String, dynamic>? body}) {
    return _write(
      () => _client.put(_uri(path), headers: _writeHeaders(accessToken), body: _encode(body)),
    );
  }

  Future<Object?> patch(String path, {required String accessToken, Map<String, dynamic>? body}) {
    return _write(
      () => _client.patch(_uri(path), headers: _writeHeaders(accessToken), body: _encode(body)),
    );
  }

  Future<Object?> delete(
    String path, {
    required String accessToken,
    Map<String, dynamic> query = const {},
  }) {
    return _write(() => _client.delete(_uri(path, query), headers: _writeHeaders(accessToken)));
  }

  /// Sends a file as `file`, beside [fields].
  ///
  /// @throws [TransferCancelledException]
  /// @throws [FileSystemException] when the file cannot be read
  Future<Object?> upload(
    String path, {
    required String accessToken,
    required File file,
    required String filename,
    http.MediaType? contentType,
    Map<String, String> fields = const {},
    TransferProgress? onProgress,
    TransferCancellation? cancellation,
  }) {
    return _transfer(cancellation, isWrite: true, (abort, noteProgress) async {
      late final _UploadRequest request;
      request = _UploadRequest(
        'POST',
        _uri(path),
        abortTrigger: abort,
        onSent: (sentBytes) {
          noteProgress();
          onProgress?.call(sentBytes / request.contentLength);
        },
      )
        ..followRedirects = false
        ..headers.addAll({...ApiConfig.getAuthHeaders(accessToken), ..._languageHeader})
        ..fields.addAll(fields)
        ..files.add(await http.MultipartFile.fromPath(
          'file',
          file.path,
          filename: filename,
          contentType: contentType,
        ));
      final response = await http.Response.fromStream(await _client.send(request));
      return _withExactAmounts(_decode(response));
    });
  }

  /// Writes the answer into [target], which is gone again when that fails.
  ///
  /// @throws [TransferCancelledException]
  /// @throws [FileSystemException] when the file cannot be written
  Future<void> download(
    String path, {
    required String accessToken,
    required File target,
    required int? expectedBytes,
    TransferProgress? onProgress,
    TransferCancellation? cancellation,
  }) {
    return _transfer(cancellation, isWrite: false, (abort, noteProgress) async {
      // A redirect would take the credentials along to another host
      final request = http.AbortableRequest('GET', _uri(path), abortTrigger: abort)
        ..followRedirects = false
        ..headers.addAll(ApiConfig.getAuthHeaders(accessToken));
      final response = await _client.send(request);
      if (response.statusCode != 200) {
        throw ForkApiException.fromResponse(await http.Response.fromStream(response));
      }

      final total = expectedBytes ?? response.contentLength;
      var isComplete = false;
      final output = await target.open(mode: FileMode.write);
      try {
        var receivedBytes = 0;
        await for (final chunk in response.stream) {
          await output.writeFrom(chunk);
          receivedBytes += chunk.length;
          noteProgress();
          if (total != null && total > 0) onProgress?.call(min(receivedBytes / total, 1));
        }
        if (total != null && receivedBytes != total) throw const ForkApiException(null);
        isComplete = !(cancellation?.isCancelled ?? false);
      } finally {
        await output.close();
        if (!isComplete) await target.delete();
      }
    });
  }

  /// Runs [send] until it ends, is cancelled or stops making progress.
  static Future<T> _transfer<T>(
    TransferCancellation? cancellation,
    Future<T> Function(Future<void> abort, void Function() noteProgress) send, {
    required bool isWrite,
  }) async {
    final abort = Completer<void>();
    void stop() {
      if (!abort.isCompleted) abort.complete();
    }

    Timer? watchdog;
    void noteProgress() {
      watchdog?.cancel();
      if (!abort.isCompleted) watchdog = Timer(_transferTimeout, stop);
    }

    unawaited(cancellation?.whenCancelled.then((_) => stop()));
    noteProgress();
    try {
      // A request that still connects does not notice that it was aborted
      final aborted = abort.future.then<T>((_) => throw const ForkApiException(null));
      return await _translateFailures(
        () => Future.any([send(abort.future, noteProgress), aborted]),
        isWrite: isWrite,
      );
    } on ForkApiException {
      if (cancellation?.isCancelled ?? false) throw const TransferCancelledException();
      rethrow;
    } finally {
      watchdog?.cancel();
    }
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

  static Map<String, String> _writeHeaders(String accessToken) => {
        ..._headers(accessToken),
        ..._languageHeader,
      };

  static Map<String, String> get _languageHeader => {'Accept-Language': appLocale.languageCode};

  static String? _encode(Map<String, dynamic>? body) => body == null ? null : jsonEncode(body);

  Future<Object?> _write(Future<http.Response> Function() request) async =>
      _withExactAmounts(await _send(request, isWrite: true));

  /// The [answer] to a write with every amount in it readable for the app.
  static Object? _withExactAmounts(Object? answer) =>
      appLocale.languageCode == 'en' ? answer : _replaceAmounts(answer);

  static Object? _replaceAmounts(Object? json) {
    if (json is List) return json.map(_replaceAmounts).toList();
    if (json is! Map<String, dynamic>) return json;

    final exact = json['amount_decimal'];
    return {
      for (final MapEntry(:key, :value) in json.entries) key: _replaceAmounts(value),
      if (json['amount'] != null && exact != null) 'amount': exact,
    };
  }

  Future<Object?> _send(
    Future<http.Response> Function() request, {
    bool isWrite = false,
  }) async =>
      _decode(await _translateFailures(() => request().timeout(_timeout), isWrite: isWrite));

  static Future<T> _translateFailures<T>(
    Future<T> Function() request, {
    required bool isWrite,
  }) async {
    ForkApiException translate(Object error) => isNeverSent(error)
        ? ForkApiException.neverSent(isWrite: isWrite)
        : const ForkApiException(null);

    try {
      return await request();
    } on http.ClientException catch (e) {
      throw translate(e);
    } on FileSystemException {
      rethrow;
    } on IOException catch (e) {
      // The http package lets TLS failures through as they are
      throw translate(e);
    } on TimeoutException {
      throw const ForkApiException(null);
    }
  }

  static Object? _decode(http.Response response) {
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
