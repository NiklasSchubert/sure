import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/quick_categorize_publisher.dart';
import 'package:sure_mobile/models/category.dart' as models;

import '../support/category_fakes.dart';

class _Database extends FakeDatabase {
  _Database(super.initial);

  Future<void> Function()? beforeRead;

  @override
  Future<Map<String, dynamic>?> getTransactionByServerId(String serverId) async {
    final row = rows.values.where((row) => row['server_id'] == serverId).firstOrNull;
    final interruption = beforeRead;
    beforeRead = null;
    await interruption?.call();
    return row;
  }
}

void main() {
  final food = models.Category(id: 'food', name: 'Food');
  final fun = models.Category(id: 'fun', name: 'Fun');

  late List<String> calls;
  late _Database database;
  late bool isSignedIn;
  late QuickCategorizePublisher publisher;

  Map<String, dynamic> row(String id) => {
        'local_id': 'local-$id',
        'server_id': id,
        'name': 'Shop $id',
        'category_id': null,
        'category_name': null,
      };
  String? categoryOf(String id) => database.rows['local-$id']?['category_id'] as String?;

  setUp(() {
    calls = [];
    isSignedIn = true;
    database = _Database([row('a'), row('b')]);
    publisher = QuickCategorizePublisher(
      transactions: FakeTransactionsProvider(calls),
      isSignedIn: () => isSignedIn,
      sync: (token) async => calls.add('sync with $token'),
      refreshWidgets: (token) async => calls.add('widgets with $token'),
      database: database,
    );
  });

  Future<void> publish(Set<String> ids, models.Category? category) =>
      publisher.publish(accessToken: 't', transactionIds: ids, category: category);

  test('the cache is right before the server is asked again', () async {
    await publish({'a', 'unknown'}, food);

    expect(database.rows['local-a'], {...row('a'), 'category_id': 'food', 'category_name': 'Food'});
    expect(database.rows['local-b'], row('b'));
    expect(calls, ['reload transactions']);
  });

  test('budgets reload with each change', () async {
    final revisionBefore = categoryRevision.value;
    await publish({'a'}, food);
    await publish({'b'}, food);
    expect(categoryRevision.value, revisionBefore + 2);
  });

  group('closing', () {
    test('syncs once for all changes', () async {
      await publish({'a'}, food);
      await publish({'b'}, food);
      calls.clear();

      publisher.close();
      expect(calls, isEmpty);
      await pumpEventQueue();
      expect(calls, ['sync with t', 'widgets with t']);
    });

    test('syncs nothing without a change', () async {
      publisher.close();
      await pumpEventQueue();
      expect(calls, isEmpty);
    });

    test('syncs nothing after signing out', () async {
      await publish({'a'}, food);
      calls.clear();
      isSignedIn = false;
      publisher.close();
      await pumpEventQueue();
      expect(calls, isEmpty);
    });

    test('lets a change saved afterwards sync itself, once', () async {
      database.beforeRead = () async => publisher.close();
      await publish({'a'}, food);
      await pumpEventQueue();
      expect(calls, ['reload transactions', 'sync with t', 'widgets with t']);
    });
  });

  test('an undo takes the category out of the cache', () async {
    await publish({'a'}, food);
    await publish({'a'}, null);

    expect(database.rows['local-a'], row('a'));
  });

  test('does nothing for no transactions', () async {
    await publish({}, food);
    expect(calls, isEmpty);
  });

  test('does not fill the cache again after signing out', () async {
    isSignedIn = false;
    await publish({'a'}, food);
    expect(calls, isEmpty);
  });

  test('a lost answer is only cleared up by a sync', () async {
    await publisher.publishUnknown(accessToken: 't');
    expect(calls, ['sync with t', 'widgets with t']);

    publisher.close();
    await pumpEventQueue();
    expect(calls, hasLength(2));
  });

  test('a slow write does not replace a newer category', () async {
    database.beforeRead = () => publish({'a'}, fun);
    await publish({'a'}, food);

    expect(categoryOf('a'), 'fun');
  });
}
