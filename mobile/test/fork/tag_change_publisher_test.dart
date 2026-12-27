import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/tag_cache.dart';
import 'package:sure_mobile/fork/tag_change_publisher.dart';
import 'package:sure_mobile/fork/tag_edit_service.dart';
import 'package:sure_mobile/models/transaction_tag.dart';

import '../support/category_fakes.dart';
import '../support/tag_fakes.dart';

void main() {
  final trip = TransactionTag(id: 'trip', name: 'Trip', color: '#e99537');
  final work = TransactionTag(id: 'work', name: 'Work', color: '#4da568');

  late List<String> calls;
  late List<TransactionTag> serverTags;
  late FutureOr<http.Response> Function() onList;
  late FakeDatabase database;
  late TagCache cache;
  late FakeTagsProvider tagsProvider;
  late TagChangePublisher publisher;

  http.Response list(List<TransactionTag> tags) => http.Response(encodeTags(tags), 200);

  Map<String, dynamic> row(String localId, String ids, String names, {String status = 'synced'}) =>
      {
        'local_id': localId,
        'name': 'Shop $localId',
        'tag_ids': ids,
        'tag_names': names,
        'sync_status': status,
      };

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    calls = [];
    serverTags = [trip, work];
    onList = () => list(serverTags);
    cache = TagCache();
    await cache.replace([trip, work]);
    tagsProvider = FakeTagsProvider(calls);
    database = FakeDatabase([
      row('1', '["trip"]', '["Trip"]'),
      row('2', '["trip","work"]', '["Trip","Work"]', status: 'pending'),
      row('3', '["work"]', '["Work"]'),
      {'local_id': '4', 'tag_ids': null, 'tag_names': null},
    ]);
    publisher = TagChangePublisher(
      tagsProvider: tagsProvider,
      transactionsProvider: FakeTransactionsProvider(calls),
      service: TagEditService(client: MockClient((_) async => onList())),
      cache: cache,
      database: database,
    );
  });

  Future<void> publish(TagReplacements replacements) =>
      publisher.publish(accessToken: 't', replacements: replacements);

  test('a deleted tag leaves the cached transactions, uploaded or not', () async {
    serverTags = [work];
    await publish({'trip': null});

    expect(database.rows['1'], row('1', '[]', '[]'));
    expect(database.rows['2'], row('2', '["work"]', '["Work"]', status: 'pending'));
    expect(database.rows['3'], row('3', '["work"]', '["Work"]'));
    expect(database.rows['4']?['tag_ids'], isNull);
    expect(cache.tags.map((tag) => tag.id), ['work']);
  });

  test('no transaction keeps a tag when all are deleted, uploaded or not', () async {
    serverTags = [];
    await publish({'trip': null, 'work': null});

    expect(database.rows['1'], row('1', '[]', '[]'));
    expect(database.rows['2'], row('2', '[]', '[]', status: 'pending'));
    expect(database.rows['3'], row('3', '[]', '[]'));
    expect(cache.tags, isEmpty);
  });

  test('a replaced tag becomes the other one, once, and the server is asked again', () async {
    serverTags = [work];
    await publish({'trip': work});

    expect(database.rows['1'], row('1', '["work"]', '["Work"]'));
    expect(database.rows['2'], row('2', '["work"]', '["Work"]', status: 'pending'));
    expect(calls, ['clear tags', 'fetch tags', 'reload transactions', 'sync transactions']);
  });

  test('a slow server does not keep the old data on screen', () async {
    onList = () => Completer<http.Response>().future;
    tagsProvider.fetching = Completer<void>().future;
    unawaited(publish({'trip': null}));
    await pumpEventQueue();

    expect(calls, containsAll(['clear tags', 'reload transactions', 'sync transactions']));
    expect(cache.tags.map((tag) => tag.id), ['work']);
    expect(database.rows['1'], row('1', '[]', '[]'));
  });

  test('a renamed tag is synced, since a running sync can bring back its old name', () async {
    final renamed = TransactionTag(id: 'trip', name: 'Journey', color: '#e99537');
    serverTags = [renamed, work];
    await publish({'trip': renamed});

    expect(database.rows['2'],
        row('2', '["trip","work"]', '["Journey","Work"]', status: 'pending'));
    expect(calls, contains('sync transactions'));
  });

  test('a new tag or color needs no sync', () async {
    final recolored = TransactionTag(id: 'trip', name: 'Trip', color: '#6471eb');
    final created = TransactionTag(id: 'new', name: 'Garden', color: '#e99537');
    serverTags = [recolored, work, created];
    await publish({'trip': recolored});
    await publish({'new': created});

    expect(calls, contains('fetch tags'));
    expect(calls, isNot(contains('sync transactions')));
  });

  test('a new tag does not pass for the complete list when that is unknown', () async {
    SharedPreferences.setMockInitialValues({});
    final emptyCache = TagCache();
    onList = () => http.Response('', 500);
    await TagChangePublisher(
      tagsProvider: tagsProvider,
      transactionsProvider: FakeTransactionsProvider(calls),
      service: TagEditService(client: MockClient((_) async => onList())),
      cache: emptyCache,
      database: database,
    ).publish(accessToken: 't', replacements: {'trip': trip});

    expect(emptyCache.hasList, isFalse);
    final restarted = TagCache();
    await restarted.load();
    expect(restarted.tags, isEmpty);
  });

  test('a list that cannot be loaded afterwards does not undo the change', () async {
    onList = () => http.Response('', 500);
    await publish({'trip': null});

    expect(cache.tags.map((tag) => tag.id), ['work']);
    expect(calls, contains('fetch tags'));
  });

  test('a broken local database does not stop the rest', () async {
    database.isBroken = true;
    await publish({'trip': null});

    expect(calls, contains('fetch tags'));
  });

  test('a transaction edited or uploaded meanwhile keeps that', () async {
    database.beforeReread = (localId) {
      if (localId == '1') {
        database.rows = {...database.rows, '1': row('1', '["work"]', '["Work"]')};
      }
      if (localId == '2') {
        database.rows = {
          ...database.rows,
          '2': {...row('2', '["trip"]', '["Trip"]'), 'server_id': 's2'},
        };
      }
    };
    await publish({'trip': null});

    expect(database.rows['1'], row('1', '["work"]', '["Work"]'));
    expect(database.rows['2'], {...row('2', '[]', '[]'), 'server_id': 's2'});
  });

  test('waits for a running load, which would bring back the old list', () async {
    tagsProvider.isLoading = true;
    final publishing = publish({'trip': null});
    await pumpEventQueue();
    expect(calls, isNot(contains('fetch tags')));

    tagsProvider.finishLoading();
    await publishing;
    expect(calls, containsAllInOrder(['clear tags', 'fetch tags']));
  });

  group('refresh', () {
    Future<void> refresh() => publisher.refresh(accessToken: 't');

    test('publishes nothing when nothing changed', () async {
      tagsProvider
        ..hasFetched = true
        ..tags = [trip, work];
      await refresh();

      expect(calls, isEmpty);
    });

    test('publishes when the provider holds another list', () async {
      tagsProvider
        ..hasFetched = true
        ..tags = [work];
      await refresh();

      expect(calls, contains('fetch tags'));
    });

    test('brings a tag renamed elsewhere to the cached transactions', () async {
      serverTags = [TransactionTag(id: 'trip', name: 'Journey', color: '#e99537'), work];
      await refresh();

      expect(database.rows['1'], row('1', '["trip"]', '["Journey"]'));
      expect(calls, contains('sync transactions'));
    });

    test('removes a tag deleted elsewhere and asks what became of it', () async {
      serverTags = [work];
      await refresh();

      expect(database.rows['1'], row('1', '[]', '[]'));
      expect(calls, contains('sync transactions'));
    });

    test('a list requested before a change does not undo it', () async {
      final slowList = Completer<http.Response>();
      onList = () => slowList.future;
      final refreshing = refresh();
      await pumpEventQueue();

      serverTags = [work];
      onList = () => list(serverTags);
      await publish({'trip': null});
      slowList.complete(list([trip, work]));
      await refreshing;

      expect(cache.tags.map((tag) => tag.id), ['work']);
    });
  });

  group('when the answer gets lost', () {
    Future<void> replaceLosingAnswer() => publisher.write<void>(
          () => throw const ForkApiException(null),
          accessToken: 't',
          expected: {'trip': work},
        );

    test('a replacement that happened is published', () async {
      serverTags = [work];
      await expectLater(replaceLosingAnswer(), throwsA(isA<ForkApiException>()));
      await pumpEventQueue();

      expect(database.rows['1'], row('1', '["work"]', '["Work"]'));
      expect(cache.unconfirmedReplacements, isEmpty);
    });

    test('a replacement that did not happen is not, until the tag is gone', () async {
      await expectLater(replaceLosingAnswer(), throwsA(isA<ForkApiException>()));
      await pumpEventQueue();
      expect(database.rows['1'], row('1', '["trip"]', '["Trip"]'));

      serverTags = [work];
      await publisher.refresh(accessToken: 't');
      expect(database.rows['1'], row('1', '["work"]', '["Work"]'));
    });
  });

  test('a refused request loads the tags again but expects nothing', () async {
    serverTags = [trip];
    final write = publisher.write<void>(
      () => throw const ForkApiException(422),
      accessToken: 't',
      expected: {'trip': null},
    );
    await expectLater(write, throwsA(isA<ForkApiException>()));
    await pumpEventQueue();

    expect(cache.unconfirmedReplacements, isEmpty);
    expect(cache.tags.map((tag) => tag.id), ['trip']);
  });
}
