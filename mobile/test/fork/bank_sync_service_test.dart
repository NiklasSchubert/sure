import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';

void main() {
  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  Future<PresenceSyncResult> requestWith(http.Response response, {bool force = false}) {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/sync/presence');
      return response;
    });
    return BankSyncService(client: client).requestPresenceSync(accessToken: 't', force: force);
  }

  test('reports a started sync', () async {
    final result = await requestWith(
      json({'status': 'started', 'sync_id': 's1', 'retry_after_seconds': 1800}, 202),
    );

    expect(
      result,
      isA<PresenceSyncStarted>()
          .having((r) => r.syncId, 'syncId', 's1')
          .having((r) => r.retryAfter, 'retryAfter', const Duration(minutes: 30)),
    );
  });

  test('reports fresh data', () async {
    final result = await requestWith(
      json({'status': 'fresh', 'last_sync_age_seconds': 412, 'retry_after_seconds': 1388}),
    );

    expect(
      result,
      isA<PresenceSyncFresh>()
          .having((r) => r.lastSyncAge, 'lastSyncAge', const Duration(seconds: 412))
          .having((r) => r.retryAfter, 'retryAfter', const Duration(seconds: 1388)),
    );
  });

  test('reports why the server cannot sync', () async {
    final result = await requestWith(json({'status': 'unavailable', 'reason': 'no_public_ip'}));

    expect(result, isA<PresenceSyncUnavailable>().having((r) => r.reason, 'reason', 'no_public_ip'));
  });

  test('sends force only when asked', () async {
    final sentBodies = <Object?>[];
    final client = MockClient((request) async {
      sentBodies.add(jsonDecode(request.body));
      return json({'status': 'unavailable', 'reason': 'no_public_ip'});
    });
    final service = BankSyncService(client: client);

    await service.requestPresenceSync(accessToken: 't');
    await service.requestPresenceSync(accessToken: 't', force: true);

    expect(sentBodies, [
      {'force': false},
      {'force': true},
    ]);
  });

  test('tells a server without the endpoint from other failures', () async {
    expect(
      await requestWith(http.Response('<html>Not found</html>', 404)),
      isA<PresenceSyncUnsupported>(),
    );
    expect(
      await requestWith(json({'error': 'not_found'}, 404)),
      isA<PresenceSyncFailed>().having((r) => r.statusCode, 'statusCode', 404),
    );
    expect(
      await requestWith(json({'error': 'unauthorized'}, 401)),
      isA<PresenceSyncFailed>().having((r) => r.statusCode, 'statusCode', 401),
    );
  });

  test('reports a missing connection as a failure without status', () async {
    final client = MockClient((_) async => throw http.ClientException('offline'));

    final result = await BankSyncService(client: client).requestPresenceSync(accessToken: 't');

    expect(result, isA<PresenceSyncFailed>().having((r) => r.statusCode, 'statusCode', isNull));
  });

  group('sync state', () {
    Future<bool?> terminalWith(http.Response response) {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/syncs/s1');
        return response;
      });
      return BankSyncService(client: client).isSyncTerminal(accessToken: 't', syncId: 's1');
    }

    test('reads terminal', () async {
      expect(await terminalWith(json({'data': {'id': 's1', 'terminal': true}})), isTrue);
      expect(await terminalWith(json({'data': {'id': 's1', 'terminal': false}})), isFalse);
    });

    test('is unknown when the sync cannot be read', () async {
      expect(await terminalWith(json({'error': 'not_found'}, 404)), isNull);
      expect(await terminalWith(json({'data': null})), isNull);
    });
  });
}
