import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/recurring_service.dart';

void main() {
  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  test('pages through the whole list', () async {
    final requestedPages = <String?>[];
    final client = MockClient((request) async {
      final page = request.url.queryParameters['page'];
      requestedPages.add(page);
      expect(request.url.queryParameters['per_page'], '100');
      return json({
        'recurring_transactions': [
          {'id': 'r$page'},
        ],
        'pagination': {'page': int.parse(page ?? '1'), 'total_pages': 2},
      });
    });

    final all = await RecurringService(client: client).fetchAll(accessToken: 't');

    expect(requestedPages, ['1', '2']);
    expect(all.map((s) => s['id']), ['r1', 'r2']);
  });

  test('changes the status with a PATCH', () async {
    late http.Request sent;
    final client = MockClient((request) async {
      sent = request;
      return json({'id': 'r1', 'status': 'inactive'});
    });

    final updated = await RecurringService(client: client).setStatus(
      accessToken: 't',
      id: 'r1',
      status: 'inactive',
    );

    expect(sent.method, 'PATCH');
    expect(sent.url.path, '/api/v1/recurring_transactions/r1');
    expect(jsonDecode(sent.body), {
      'recurring_transaction': {'status': 'inactive'},
    });
    expect(updated['status'], 'inactive');
  });

  test('deletes with a DELETE', () async {
    late http.Request sent;
    final client = MockClient((request) async {
      sent = request;
      return json({'message': 'Recurring transaction deleted successfully'});
    });

    await RecurringService(client: client).delete(accessToken: 't', id: 'r1');

    expect(sent.method, 'DELETE');
    expect(sent.url.path, '/api/v1/recurring_transactions/r1');
  });

  group('mark as recurring', () {
    Future<MarkRecurringOutcome> markWith(http.Response response) {
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/transactions/t1/mark_as_recurring');
        return response;
      });
      return RecurringService(client: client).markAsRecurring(accessToken: 't', transactionId: 't1');
    }

    test('reports a new series', () async {
      expect(await markWith(json({'id': 'r1'}, 201)), MarkRecurringOutcome.created);
    });

    test('reports an existing series', () async {
      expect(await markWith(json({'error': 'conflict'}, 409)), MarkRecurringOutcome.alreadyRecurring);
    });

    test('tells a missing transaction from a server without the endpoint', () async {
      expect(
        await markWith(json({'error': 'not_found', 'message': 'Transaction not found'}, 404)),
        MarkRecurringOutcome.transactionNotFound,
      );
      expect(
        await markWith(json({'status': 404, 'error': 'Not Found'}, 404)),
        MarkRecurringOutcome.unsupportedByServer,
      );
      expect(
        await markWith(http.Response('<html>The page you were looking for does not exist</html>', 404)),
        MarkRecurringOutcome.unsupportedByServer,
      );
    });

    test('throws on other failures', () async {
      expect(
        markWith(json({'error': 'validation_failed'}, 422)),
        throwsA(isA<ForkApiException>().having((e) => e.statusCode, 'status', 422)),
      );
    });
  });

  test('reports an expired session', () async {
    final client = MockClient((_) async => json({'error': 'unauthorized'}, 401));

    expect(
      RecurringService(client: client).fetchAll(accessToken: 't'),
      throwsA(isA<ForkApiException>().having((e) => e.isUnauthorized, 'unauthorized', isTrue)),
    );
  });

  test('reports a missing connection as a network error', () async {
    final client = MockClient((_) async => throw http.ClientException('offline'));

    expect(
      RecurringService(client: client).fetchAll(accessToken: 't'),
      throwsA(isA<ForkApiException>().having((e) => e.isNetworkError, 'network', isTrue)),
    );
  });
}
