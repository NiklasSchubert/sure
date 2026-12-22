import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_cache.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/models/category.dart' as models;

import '../support/category_fakes.dart';

void main() {
  final food = models.Category(id: 'food', name: 'Food');
  final travel = models.Category(id: 'travel', name: 'Travel');

  late List<String> calls;
  late FakeDatabase database;
  late CategoryCache cache;
  late FakeCategoriesProvider categoriesProvider;
  late CategoryChangePublisher publisher;

  Map<String, dynamic> row(String localId, String? categoryId, {String status = 'synced'}) => {
        'local_id': localId,
        'name': 'Shop $localId',
        'category_id': categoryId,
        'category_name': categoryId,
        'sync_status': status,
      };

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls = [];
    cache = CategoryCache();
    categoriesProvider = FakeCategoriesProvider(calls);
    database = FakeDatabase([
      row('1', 'food'),
      row('2', 'food', status: 'pending'),
      row('3', 'travel'),
      row('4', null),
    ]);
    publisher = CategoryChangePublisher(
      categoriesProvider: categoriesProvider,
      transactionsProvider: FakeTransactionsProvider(calls),
      cache: cache,
      database: database,
    );
  });

  Future<void> publish(CategoryReplacements replacements) => publisher.publish(
        accessToken: 't',
        categories: [travel],
        replacements: replacements,
      );

  test('a deleted category leaves the cached transactions, uploaded or not', () async {
    await publish({'food': null});

    expect(database.rows['1'], {...row('1', null), 'category_name': null});
    expect(database.rows['2'], {...row('2', null, status: 'pending'), 'category_name': null});
    expect(database.rows['3'], row('3', 'travel'));
  });

  test('a merged category becomes its target and the server is asked again', () async {
    await publish({'food': travel});

    expect(database.rows['1']?['category_id'], 'travel');
    expect(database.rows['1']?['category_name'], 'Travel');
    expect(calls, [
      'clear categories',
      'fetch categories',
      'reload transactions',
      'sync transactions',
    ]);
  });

  test('a renamed category needs no sync', () async {
    await publish({'food': models.Category(id: 'food', name: 'Eating')});

    expect(database.rows['1']?['category_id'], 'food');
    expect(database.rows['1']?['category_name'], 'Eating');
    expect(calls, isNot(contains('sync transactions')));
  });

  test('the cache takes the new list, even an empty one', () async {
    await cache.save([food]);
    await publisher.publish(accessToken: 't', categories: [], replacements: {'food': null});

    expect(cache.categories, isEmpty);
  });

  test('a broken local database does not stop the rest', () async {
    database.isBroken = true;
    await publish({'food': null});

    expect(calls, contains('fetch categories'));
  });

  test('an upload that finishes meanwhile keeps its result', () async {
    database.beforeReread = (localId) {
      if (localId != '2') return;
      database.rows = {
        ...database.rows,
        '2': {...row('2', 'food'), 'server_id': 's2'},
      };
    };
    await publish({'food': travel});

    expect(database.rows['2'], {
      ...row('2', 'travel'),
      'category_name': 'Travel',
      'server_id': 's2',
    });
  });

  test('a transaction that got another category or was deleted meanwhile is left alone', () async {
    database.beforeReread = (localId) {
      if (localId == '1') database.rows = {'1': row('1', 'travel')};
    };
    await publish({'food': null});

    expect(database.rows, {'1': row('1', 'travel')});
  });

  test('waits for a running load, which would bring back the old list', () async {
    categoriesProvider.isLoading = true;
    final publishing = publish({'food': null});
    await pumpEventQueue();
    expect(calls, isNot(contains('fetch categories')));

    await cache.save([food, travel]);
    categoriesProvider.finishLoading();
    await publishing;

    expect(calls, containsAllInOrder(['clear categories', 'fetch categories']));
    expect(cache.categories.map((c) => c.id), ['travel']);
  });

  test('a slow server does not keep the old data on screen', () async {
    categoriesProvider.fetching = Completer<void>().future;
    unawaited(publish({'food': null}));
    await pumpEventQueue();

    expect(calls, containsAll(['clear categories', 'reload transactions', 'sync transactions']));
    expect(cache.categories.map((c) => c.id), ['travel']);
  });

  group('catching up with a loaded list', () {
    Future<void> catchUp(List<models.Category> loaded) =>
        publisher.catchUp(accessToken: 't', categories: loaded);

    setUp(() => categoriesProvider.categories = [food, travel]);

    test('publishes a merge whose answer got lost, once', () async {
      publisher.expect({'food': travel});
      await catchUp([travel]);
      expect(database.rows['1']?['category_id'], 'travel');

      calls.clear();
      categoriesProvider.categories = [travel];
      await catchUp([travel]);
      expect(calls, isEmpty);
    });

    test('waits while the category still exists', () async {
      publisher.expect({'food': null});
      await catchUp([food, travel]);
      expect(calls, isEmpty);
      expect(database.rows['1'], row('1', 'food'));

      await catchUp([travel]);
      expect(database.rows['1']?['category_id'], isNull);
    });

    test('a later answer for the same category counts instead', () async {
      publisher.expect({'food': null});
      await publish({'food': travel});
      await catchUp([travel]);

      expect(database.rows['1']?['category_id'], 'travel');
    });

    test('publishes when the provider holds another list', () async {
      await catchUp([models.Category(id: 'food', name: 'Eating'), travel]);

      expect(calls, contains('fetch categories'));
    });

    test('leaves a provider alone that has not loaded or only has the first page', () async {
      final many = [for (var i = 0; i < 101; i++) models.Category(id: '$i', name: '$i')];

      categoriesProvider.categories = many.take(100).toList();
      await catchUp(many);
      categoriesProvider.hasFetched = false;
      await catchUp([travel]);

      expect(calls, isEmpty);
    });
  });

  test('replacements cover edits, new and removed categories', () {
    final renamed = models.Category(id: 'food', name: 'Eating');
    final created = models.Category(id: 'new', name: 'New');

    List<String> namesAfter(CategoryReplacements replacements) =>
        withReplacements([food, travel], replacements).map((c) => c.name).toList();

    expect(namesAfter({'food': renamed}), ['Travel', 'Eating']);
    expect(namesAfter({'new': created}), ['Food', 'Travel', 'New']);
    expect(namesAfter({'food': travel}), ['Travel']);
    expect(namesAfter({'food': null}), ['Travel']);
  });
}
