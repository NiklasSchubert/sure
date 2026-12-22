import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/strings/tag_strings.dart';
import 'package:sure_mobile/fork/tag_edit_service.dart';

void main() {
  late http.Request sent;

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  TagEditService serviceAnswering(http.Response response) {
    return TagEditService(
      client: MockClient((request) async {
        sent = request;
        return response;
      }),
    );
  }

  const tag = {'id': 't1', 'name': 'Trip', 'color': '#e99537'};
  const draft = TagDraft(name: 'Trip', color: '#e99537');

  test('reads the plain list the server sends', () async {
    final all = await serviceAnswering(json([tag])).fetchAll(accessToken: 't');

    expect(sent.url.path, '/api/v1/tags');
    expect(all.single.name, 'Trip');
    expect(all.single.color, '#e99537');
  });

  test('creates', () async {
    final created = await serviceAnswering(json(tag, 201)).create(accessToken: 't', draft: draft);

    expect(sent.method, 'POST');
    expect(sent.url.path, '/api/v1/tags');
    expect(jsonDecode(sent.body), {
      'tag': {'name': 'Trip', 'color': '#e99537'},
    });
    expect(created.id, 't1');
  });

  test('updates', () async {
    await serviceAnswering(json(tag)).update(accessToken: 't', id: 't1', draft: draft);

    expect(sent.method, 'PATCH');
    expect(sent.url.path, '/api/v1/tags/t1');
    expect(jsonDecode(sent.body), {
      'tag': {'name': 'Trip', 'color': '#e99537'},
    });
  });

  test('deletes', () async {
    await serviceAnswering(http.Response('', 204)).delete(accessToken: 't', id: 't1');

    expect(sent.method, 'DELETE');
    expect(sent.url.path, '/api/v1/tags/t1');
  });

  test('replaces', () async {
    await serviceAnswering(http.Response('', 204))
        .replace(accessToken: 't', id: 't1', replacementId: 't2');

    expect(sent.method, 'POST');
    expect(sent.url.path, '/api/v1/tags/t1/replacement');
    expect(jsonDecode(sent.body), {'replacement_tag_id': 't2'});
  });

  test('counts transactions, or does not know', () async {
    final counting = serviceAnswering(json({
      'transactions': <Object>[],
      'pagination': {'total_count': 12},
    }));
    expect(await counting.countTransactions(accessToken: 't', id: 't1'), 12);
    expect(sent.url.path, '/api/v1/transactions');
    expect(sent.url.queryParameters['tag_ids'], 't1');

    final failing = serviceAnswering(json({'error': 'internal_server_error'}, 500));
    expect(await failing.countTransactions(accessToken: 't', id: 't1'), isNull);
  });

  group('failures in words', () {
    const strings = TagStrings(Locale('de'));

    Future<String> failureOf(http.Response response) async {
      try {
        await serviceAnswering(response).replace(accessToken: 't', id: 't1', replacementId: 't2');
      } on ForkApiException catch (e) {
        return strings.failure(e);
      }
      fail('Expected a failure');
    }

    test('the server explains what is wrong with the input', () async {
      expect(
        await failureOf(json({'error': 'Name has already been taken'}, 422)),
        'Name has already been taken',
      );
    });

    test('a missing tag differs from a server without the endpoint', () async {
      expect(
        await failureOf(json({'error': 'not_found', 'message': 'Tag not found'}, 404)),
        'Tag not found',
      );
      expect(await failureOf(json({'error': 'Tag not found'}, 404)), 'Tag not found');

      const unsupported =
          'Der Server kann Tags noch nicht über die App ersetzen. Ohne Ersatz kannst du den Tag löschen.';
      expect(await failureOf(json({'status': 404, 'error': 'Not Found'}, 404)), unsupported);
      expect(await failureOf(http.Response('<html></html>', 404)), unsupported);
    });

    test('server faults, a lost connection and an expired session have own texts', () async {
      expect(
        await failureOf(json({'error': 'Failed to update tag'}, 500)),
        'Die Tags konnten nicht geändert werden',
      );
      expect(strings.failure(const ForkApiException(null)), 'Keine Verbindung zum Server');
      expect(await failureOf(json({'error': 'unauthorized'}, 401)), strings.signInAgain);
    });
  });
}
