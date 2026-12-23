import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/providers/categories_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Answers in pages of 100, but [failingPage] with [status].
  MockClient server({required int count, int? failingPage, int status = 500}) =>
      MockClient((request) async {
        final page = int.parse(request.url.queryParameters['page'] ?? '1');
        if (page == failingPage) return http.Response('{}', status);
        final ids = List.generate(count, (index) => '$index').skip((page - 1) * 100).take(100);
        return http.Response(
          jsonEncode({
            'categories': [
              for (final id in ids) {'id': id, 'name': 'Category $id'},
            ],
            'pagination': {
              'page': page,
              'per_page': 100,
              'total_count': count,
              'total_pages': (count / 100).ceil(),
            },
          }),
          200,
        );
      });

  Future<CategoriesProvider> fetchFrom(MockClient client) async {
    final provider = CategoriesProvider();
    await http.runWithClient(() => provider.fetchCategories(accessToken: 't'), () => client);
    return provider;
  }

  test('the pickers get every category', () async {
    final provider = await fetchFrom(server(count: 230));

    expect(provider.categories, hasLength(230));
    expect(provider.categories.last.id, '229');
    expect(provider.hasFetched, isTrue);
  });

  test('a page that fails makes no short list pass for the whole one', () async {
    final provider = await fetchFrom(server(count: 230, failingPage: 2));

    expect(provider.categories, isEmpty);
    expect(provider.hasFetched, isFalse);
    expect(provider.error, 'Failed to fetch categories');
  });

  test('tells an expired session', () async {
    final provider = await fetchFrom(server(count: 1, failingPage: 1, status: 401));

    expect(provider.error, 'unauthorized');
  });
}
