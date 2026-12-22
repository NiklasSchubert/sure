import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/category_edit_service.dart';
import 'package:sure_mobile/fork/strings/category_management_strings.dart';

void main() {
  late http.Request sent;

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  CategoryEditService serviceAnswering(http.Response response) {
    return CategoryEditService(
      client: MockClient((request) async {
        sent = request;
        return response;
      }),
    );
  }

  final category = {'id': 'c1', 'name': 'Food', 'parent': null, 'subcategories_count': 0};

  test('reads every page', () async {
    final service = CategoryEditService(
      client: MockClient((request) async {
        final page = int.parse(request.url.queryParameters['page']!);
        return json({
          'categories': [
            {...category, 'id': 'c$page'},
          ],
          'pagination': {'page': page, 'total_pages': 2},
        });
      }),
    );

    final all = await service.fetchAll(accessToken: 't');

    expect(all.map((c) => c.id), ['c1', 'c2']);
  });

  test('creates a top-level category and leaves the icon to the server', () async {
    const draft = CategoryDraft(name: 'Food', color: '#e99537', icon: null, parentId: null);
    final created =
        await serviceAnswering(json(category, 201)).create(accessToken: 't', draft: draft);

    expect(sent.method, 'POST');
    expect(sent.url.path, '/api/v1/categories');
    expect(jsonDecode(sent.body), {
      'category': {'name': 'Food', 'color': '#e99537', 'parent_id': null},
    });
    expect(created.id, 'c1');
  });

  test('updates a subcategory without sending a color', () async {
    const draft = CategoryDraft(name: 'Food', color: '#e99537', icon: 'pizza', parentId: 'p1');
    await serviceAnswering(json(category)).update(accessToken: 't', id: 'c1', draft: draft);

    expect(sent.method, 'PATCH');
    expect(sent.url.path, '/api/v1/categories/c1');
    expect(jsonDecode(sent.body), {
      'category': {'name': 'Food', 'icon': 'pizza', 'parent_id': 'p1'},
    });
  });

  test('deletes with and without a replacement', () async {
    final service = serviceAnswering(http.Response('', 204));

    await service.delete(accessToken: 't', id: 'c1', replacementId: 'c2');
    expect(sent.method, 'DELETE');
    expect(sent.url.path, '/api/v1/categories/c1');
    expect(sent.url.queryParameters, {'replacement_category_id': 'c2'});

    await service.delete(accessToken: 't', id: 'c1');
    expect(sent.url.queryParameters, isEmpty);
  });

  test('merges into the target', () async {
    final target = await serviceAnswering(json(category))
        .merge(accessToken: 't', targetId: 'c1', sourceIds: ['c2', 'c3']);

    expect(sent.method, 'POST');
    expect(sent.url.path, '/api/v1/categories/merge');
    expect(jsonDecode(sent.body), {
      'target_id': 'c1',
      'source_ids': ['c2', 'c3'],
    });
    expect(target.id, 'c1');
  });

  test('counts transactions, or does not know', () async {
    final counting = serviceAnswering(json({
      'transactions': <Object>[],
      'pagination': {'total_count': 12},
    }));
    expect(await counting.countTransactions(accessToken: 't', id: 'c1'), 12);
    expect(sent.url.path, '/api/v1/transactions');
    expect(sent.url.queryParameters['category_id'], 'c1');

    final failing = serviceAnswering(json({'error': 'internal_server_error'}, 500));
    expect(await failing.countTransactions(accessToken: 't', id: 'c1'), isNull);
  });

  group('failures in words', () {
    const strings = CategoryManagementStrings(Locale('de'));

    test('the server explains what is wrong with the input', () {
      const error = ForkApiException(422, message: 'Name has already been taken');
      expect(strings.failure(error), 'Name has already been taken');
    });

    test('a missing category differs from a server without the endpoint', () {
      const missing = ForkApiException(404, errorCode: 'not_found', message: 'Category not found');
      const unsupported = ForkApiException(404, errorCode: 'Not Found');

      expect(strings.failure(missing), 'Category not found');
      expect(
        strings.failure(unsupported),
        'Der Server kann Kategorien noch nicht über die App ändern',
      );
    });

    test('server faults, a lost connection and an expired session have own texts', () {
      expect(
        strings.failure(const ForkApiException(500, message: 'An unexpected error occurred')),
        'Die Kategorien konnten nicht geändert werden',
      );
      expect(strings.failure(const ForkApiException(null)), 'Keine Verbindung zum Server');
      expect(strings.failure(const ForkApiException(401)), strings.signInAgain);
    });
  });
}
