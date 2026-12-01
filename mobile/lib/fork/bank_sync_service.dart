import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../services/api_config.dart';

sealed class PresenceSyncResult {
  const PresenceSyncResult();
}

final class PresenceSyncStarted extends PresenceSyncResult {
  final String syncId;
  final Duration retryAfter;

  const PresenceSyncStarted({required this.syncId, required this.retryAfter});
}

final class PresenceSyncFresh extends PresenceSyncResult {
  final Duration lastSyncAge;
  final Duration retryAfter;

  const PresenceSyncFresh({required this.lastSyncAge, required this.retryAfter});
}

/// The server cannot fetch as user-present, so it started nothing.
final class PresenceSyncUnavailable extends PresenceSyncResult {
  final String reason;

  const PresenceSyncUnavailable(this.reason);
}

/// The server lacks the homelab initializer.
final class PresenceSyncUnsupported extends PresenceSyncResult {
  const PresenceSyncUnsupported();
}

final class PresenceSyncFailed extends PresenceSyncResult {
  // Null when the request never got a response (offline, timeout)
  final int? statusCode;

  const PresenceSyncFailed(this.statusCode);
}

class BankSyncService {
  static const _presencePath = '/api/v1/sync/presence';
  static const _timeout = Duration(seconds: 30);

  final http.Client _client;

  BankSyncService({http.Client? client}) : _client = client ?? http.Client();

  Future<PresenceSyncResult> requestPresenceSync({
    required String accessToken,
    bool force = false,
  }) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('${ApiConfig.baseUrl}$_presencePath'),
            headers: _headers(accessToken),
            body: jsonEncode({'force': force}),
          )
          .timeout(_timeout);
    } on http.ClientException {
      return const PresenceSyncFailed(null);
    } on TimeoutException {
      return const PresenceSyncFailed(null);
    }

    final body = _decodeObject(response.body);
    final isSuccess = response.statusCode >= 200 && response.statusCode < 300;
    if (!isSuccess) {
      final hasErrorCode = body?['error'] != null;
      final isMissingRoute = response.statusCode == 404 && !hasErrorCode;
      if (isMissingRoute) return const PresenceSyncUnsupported();
      return PresenceSyncFailed(response.statusCode);
    }
    if (body == null) return PresenceSyncFailed(response.statusCode);

    final retryAfter = _seconds(body['retry_after_seconds']);
    final syncId = body['sync_id'];
    return switch (body['status']) {
      'started' when syncId is String => PresenceSyncStarted(syncId: syncId, retryAfter: retryAfter),
      'fresh' => PresenceSyncFresh(
          lastSyncAge: _seconds(body['last_sync_age_seconds']),
          retryAfter: retryAfter,
        ),
      'unavailable' => PresenceSyncUnavailable(body['reason']?.toString() ?? ''),
      _ => PresenceSyncFailed(response.statusCode),
    };
  }

  /// Returns null when the state could not be read.
  Future<bool?> isSyncTerminal({required String accessToken, required String syncId}) async {
    final http.Response response;
    try {
      response = await _client
          .get(
            Uri.parse('${ApiConfig.baseUrl}/api/v1/syncs/${Uri.encodeComponent(syncId)}'),
            headers: _headers(accessToken),
          )
          .timeout(_timeout);
    } on http.ClientException {
      return null;
    } on TimeoutException {
      return null;
    }
    if (response.statusCode != 200) return null;

    final data = _decodeObject(response.body)?['data'];
    final terminal = data is Map ? data['terminal'] : null;
    return terminal is bool ? terminal : null;
  }

  Map<String, String> _headers(String accessToken) => {
        ...ApiConfig.getAuthHeaders(accessToken),
        'Content-Type': 'application/json',
      };

  static Duration _seconds(Object? value) => Duration(seconds: value is num ? value.round() : 0);

  static Map<String, dynamic>? _decodeObject(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }
}
