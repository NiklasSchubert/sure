import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/app_language.dart';

void main() {
  http.Response json(Object body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  ForkApiClient answering(http.Response response) =>
      ForkApiClient(client: MockClient((_) async => response));

  Future<ForkApiException> failureOf(ForkApiClient api) async {
    try {
      await api.get('/api/v1/things', accessToken: 't');
    } on ForkApiException catch (e) {
      return e;
    }
    fail('The request should have failed');
  }

  test('sends the token, the query and the body', () async {
    final sent = <http.Request>[];
    final api = ForkApiClient(
      client: MockClient((request) async {
        sent.add(request);
        return json({'id': '1'});
      }),
    );

    await api.get('/api/v1/things', accessToken: 't', query: {'status': 'open'});
    await api.post('/api/v1/things', accessToken: 't', body: {'name': 'New'});
    await api.patch('/api/v1/things/1', accessToken: 't', body: {'name': 'Changed'});
    await api.delete('/api/v1/things/1', accessToken: 't');

    expect(sent.map((r) => r.method), ['GET', 'POST', 'PATCH', 'DELETE']);
    expect(sent.map((r) => r.headers['Authorization']).toSet(), {'Bearer t'});
    expect(sent.first.url.queryParameters, {'status': 'open'});
    expect(sent.map((r) => r.body), ['', '{"name":"New"}', '{"name":"Changed"}', '']);
  });

  group('in German', () {
    setUp(() => debugAppLocale = const Locale('de'));
    tearDown(() => debugAppLocale = null);

    test('names the language in writes only, as reads carry amounts as text', () async {
      final languages = <String, String?>{};
      final api = ForkApiClient(
        client: MockClient((request) async {
          languages[request.method] = request.headers['Accept-Language'];
          return json({'id': '1'});
        }),
      );

      await api.get('/api/v1/things', accessToken: 't');
      await api.post('/api/v1/things', accessToken: 't');
      await api.put('/api/v1/things/1', accessToken: 't');
      await api.patch('/api/v1/things/1', accessToken: 't');
      await api.delete('/api/v1/things/1', accessToken: 't');
      expect(languages, {'GET': null, 'POST': 'de', 'PUT': 'de', 'PATCH': 'de', 'DELETE': 'de'});

      debugAppLocale = const Locale('en');
      await api.post('/api/v1/things', accessToken: 't');
      expect(languages['POST'], 'en');
    });

    test('a write answers with exact amounts, however deep they are', () async {
      const written = {'amount': '1.234 ¥', 'amount_decimal': '1234.0'};
      final api = answering(json({
        ...written,
        'rows': [
          written,
          {'side': written},
        ],
        'unknown': {'amount': '1.234 ¥', 'amount_cents': 1234},
        'missing': {'amount': null, 'amount_decimal': '1.0'},
      }));

      const exact = {'amount': '1234.0', 'amount_decimal': '1234.0'};
      expect(await api.post('/api/v1/things', accessToken: 't'), {
        ...exact,
        'rows': [
          exact,
          {'side': exact},
        ],
        'unknown': {'amount': '1.234 ¥', 'amount_cents': 1234},
        'missing': {'amount': null, 'amount_decimal': '1.0'},
      });
    });

    test('a read keeps the text, and so does a write in English', () async {
      final api = answering(json({'amount': '¥1,234', 'amount_decimal': '1234.0'}));

      final read = await api.get('/api/v1/things', accessToken: 't');
      debugAppLocale = const Locale('en');
      final written = await api.post('/api/v1/things', accessToken: 't');

      expect(read, containsPair('amount', '¥1,234'));
      expect(written, containsPair('amount', '¥1,234'));
    });

    test('words a message the server only has in English', () async {
      final failure = await failureOf(
        answering(json({'error': 'forbidden', 'message': 'The transaction is already part of a transfer.'}, 422)),
      );

      expect(failure.message, 'Die Transaktion gehört bereits zu einer Überweisung.');
    });
  });

  test('repeats a query key that has several values', () async {
    final sent = <Uri>[];
    final api = ForkApiClient(
      client: MockClient((request) async {
        sent.add(request.url);
        return json([]);
      }),
    );
    const query = {
      'ids[]': ['a', 'b'],
      'force': 'true',
    };

    await api.get('/api/v1/things', accessToken: 't', query: query);
    await api.delete('/api/v1/things', accessToken: 't', query: query);
    await api.getAllPages('/api/v1/things', accessToken: 't', key: 'things', query: query);

    expect(sent, hasLength(3));
    expect(sent.map((url) => url.queryParametersAll['ids[]']), everyElement(['a', 'b']));
    expect(sent.map((url) => url.queryParameters['force']), everyElement('true'));
  });

  test('an answer without a body is null', () async {
    final api = answering(http.Response('', 204));

    expect(await api.delete('/api/v1/things/1', accessToken: 't'), isNull);
  });

  group('all pages', () {
    for (final pagingKey in ['pagination', 'meta']) {
      test('are followed through `$pagingKey` with the filter kept', () async {
        final queries = <Map<String, String>>[];
        final api = ForkApiClient(
          client: MockClient((request) async {
            final query = request.url.queryParameters;
            queries.add(query);
            return json({
              'data': [
                {'id': query['page']},
              ],
              pagingKey: {'total_pages': 2},
            });
          }),
        );

        final all = await api.getAllPages(
          '/api/v1/things',
          accessToken: 't',
          key: 'data',
          query: {'status': 'open'},
        );

        expect(all.map((thing) => thing['id']), ['1', '2']);
        expect(queries, [
          {'status': 'open', 'page': '1', 'per_page': '100'},
          {'status': 'open', 'page': '2', 'per_page': '100'},
        ]);
      });
    }

    test('of a plain array are that array', () async {
      final api = answering(json([
        {'id': '1'},
      ]));

      final all = await api.getAllPages('/api/v1/tags', accessToken: 't', key: 'tags');

      expect(all, [
        {'id': '1'},
      ]);
    });
  });

  group('a refusal', () {
    test('carries the code and the message', () async {
      final failure = await failureOf(
        answering(json({'error': 'not_found', 'message': 'Category not found'}, 404)),
      );

      expect(failure.statusCode, 404);
      expect(failure.errorCode, 'not_found');
      expect(failure.message, 'Category not found');
      expect(failure.isNetworkError, isFalse);
    });

    test('prefers the validation messages to the general one', () async {
      final failure = await failureOf(
        answering(json({
          'error': 'validation_failed',
          'message': 'Recurring transaction could not be updated',
          'errors': ['Name muss ausgefüllt werden', 'Betrag ist keine Zahl'],
        }, 422)),
      );

      expect(failure.message, 'Name muss ausgefüllt werden, Betrag ist keine Zahl');
    });

    test('reads the message of each validation error sent as an object', () async {
      final failure = await failureOf(
        answering(json({
          'error': 'validation_failed',
          'message': 'Prices were not imported',
          'errors': [
            {'index': 0, 'message': 'date is invalid'},
            {'index': 2, 'message': 'price must be positive'},
          ],
        }, 422)),
      );

      expect(failure.message, 'date is invalid, price must be positive');
    });

    test('prefers the reasons in `details` to the general text', () async {
      final failure = await failureOf(
        answering(json({
          'error': 'Failed to update chat',
          'details': ["Title can't be blank"],
        }, 422)),
      );

      expect(failure.message, "Title can't be blank");
    });

    test('keeps the message when `details` holds numbers, not reasons', () async {
      final failure = await failureOf(
        answering(json({
          'error': 'rate_limit_exceeded',
          'message': 'Rate limit exceeded',
          'details': {'limit': 100, 'current': 101},
        }, 429)),
      );

      expect(failure.message, 'Rate limit exceeded');
    });

    test('from Rails itself has no message', () async {
      final failure = await failureOf(
        answering(json({'status': 500, 'error': 'Internal Server Error'}, 500)),
      );

      expect(failure.statusCode, 500);
      expect(failure.message, isNull);
    });

    test('reads a text sent in place of the code', () async {
      final failure = await failureOf(
        answering(json({'error': 'Name ist bereits vergeben'}, 422)),
      );

      expect(failure.message, 'Name ist bereits vergeben');
    });

    test('has no message when the server sent only a code', () async {
      final failure = await failureOf(answering(json({'error': 'unauthorized'}, 401)));

      expect(failure.isUnauthorized, isTrue);
      expect(failure.message, isNull);
    });

    test('without JSON has only a status', () async {
      final failure = await failureOf(answering(http.Response('<html></html>', 502)));

      expect(failure.statusCode, 502);
      expect(failure.errorCode, isNull);
      expect(failure.message, isNull);
    });
  });

  test('success with a broken body is a failure, not a network error', () async {
    final failure = await failureOf(answering(http.Response('<html></html>', 200)));

    expect(failure.isNetworkError, isFalse);
  });

  for (final status in [200, 422]) {
    test('a body that is not UTF-8 fails with its status $status', () async {
      final notUtf8 = http.Response.bytes(
        [0x22, 0xff, 0x22],
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

      final failure = await failureOf(answering(notUtf8));

      expect(failure.statusCode, status);
    });
  }

  for (final (name, error) in [
    ('a missing connection', http.ClientException('offline')),
    ('a failed TLS handshake', const HandshakeException('bad certificate')),
  ]) {
    test('$name is a network error', () async {
      final failure = await failureOf(
        ForkApiClient(client: MockClient((_) async => throw error)),
      );

      expect(failure.isNetworkError, isTrue);
    });
  }

  // A widget test for its fake clock
  testWidgets('no answer in time is a network error', (tester) async {
    final neverAnswers = MockClient((_) => Completer<http.Response>().future);
    ForkApiException? failure;
    unawaited(failureOf(ForkApiClient(client: neverAnswers)).then((e) => failure = e));

    await tester.pump(const Duration(seconds: 29));
    expect(failure, isNull);

    await tester.pump(const Duration(seconds: 2));
    expect(failure?.isNetworkError, isTrue);
  });
}
