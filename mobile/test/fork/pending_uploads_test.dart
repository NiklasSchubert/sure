import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/offline_storage_service.dart';
import 'package:sure_mobile/services/sync_service.dart';

import '../support/fake_sqflite.dart';
import '../support/transaction_edit_fixtures.dart';
import 'support/transfer_fixtures.dart' show FakeConnectivity;

/// Takes every upload once, like Sure's idempotency key.
class _Server {
  final requests = <String>[];
  final serverIdsByLocalId = <String, String>{};

  /// Answers in place of the server, which may have done the work before.
  FutureOr<http.Response?> Function(String request)? instead;

  late final client = MockClient((request) async {
    final name = '${request.method} ${request.url.path.split('/').last}';
    requests.add(name);
    if (request.method == 'POST') {
      final sent = (jsonDecode(request.body) as Map)['transaction'] as Map;
      final localId = sent['external_id'] as String;
      if (await instead?.call(name) case final answer?) return answer;
      final serverId = serverIdsByLocalId.putIfAbsent(localId, () => 'server-$localId');
      return jsonResponse({...transactionJson(name: sent['name'] as String), 'id': serverId}, 201);
    }
    if (await instead?.call(name) case final answer?) return answer;
    if (request.url.path.endsWith('/accounts')) return jsonResponse({'accounts': <Object>[]});
    return jsonResponse({
      'transactions': [
        for (final id in serverIdsByLocalId.values) {...transactionJson(), 'id': id},
      ],
      'pagination': {
        'page': 1,
        'per_page': 100,
        'total_count': serverIdsByLocalId.length,
        'total_pages': 1,
      },
    });
  });
}

Map<String, dynamic> _queued(String localId, {SyncStatus status = SyncStatus.pending}) => {
      ...cachedTransaction().toDatabaseMap(),
      'local_id': localId,
      'server_id': status == SyncStatus.pendingDelete ? 'server-$localId' : null,
      'sync_status': status == SyncStatus.pendingDelete ? 'pending_delete' : 'pending',
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Server server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    server = _Server();
  });

  Future<T> online<T>(Future<T> Function() body) => http.runWithClient(body, () => server.client);

  Map<Object?, Object?> statuses() => {
        for (final row in FakeSqflite.instance.transactions) row['local_id']: row['sync_status'],
      };

  Future<bool> create(TransactionsProvider provider) => provider.createTransaction(
        accessToken: 't',
        accountId: 'checking',
        name: 'Bread',
        date: '2026-11-15',
        amount: '1',
        currency: 'EUR',
        nature: 'expense',
      );

  test('a download sends what waits first', () async {
    FakeSqflite.instance.transactions = [_queued('new')];
    final result = await online(() => SyncService().syncFromServer(accessToken: 't'));

    expect(result.success, isTrue);
    expect(server.requests, ['POST transactions', 'GET transactions']);
    expect(statuses(), {'new': 'synced'});
  });

  for (final (description, answer) in <(String, http.Response Function())>[
    ('no connection', () => throw http.ClientException('refused')),
    ('a proxy without its server', () => http.Response('<html>', 502)),
    ('an expired token', () => http.Response('', 401)),
  ]) {
    test('$description leaves everything waiting and ends the sync', () async {
      FakeSqflite.instance.transactions = [
        _queued('gone', status: SyncStatus.pendingDelete),
        _queued('one'),
        _queued('two'),
      ];
      final before = statuses();
      server.instead = (_) => answer();

      final sync = await online(() async => SyncService());
      final result = await online(() => sync.performFullSync('t'));
      expect(result.success, isFalse);
      expect(result.error, isNotNull);
      expect(sync.lastSyncTime, isNull);
      expect(server.requests, ['DELETE server-gone']);
      expect(statuses(), before);

      server.instead = null;
      expect((await online(() => sync.performFullSync('t'))).success, isTrue);
      expect(statuses(), {'one': 'synced', 'two': 'synced'});
    });
  }

  test('a refused transaction is marked and does not hold up the others', () async {
    FakeSqflite.instance.transactions = [_queued('one'), _queued('two')];
    var posts = 0;
    server.instead = (request) =>
        request == 'POST transactions' && ++posts == 1 ? jsonResponse({'error': 'no'}, 422) : null;

    final result = await online(() => SyncService().performFullSync('t'));
    expect(result.success, isFalse);
    expect(result.failedCount, 1);
    expect(statuses(), {'one': 'failed', 'two': 'synced'});
  });

  test('a deletion whose answer got lost is not a failure', () async {
    FakeSqflite.instance.transactions = [_queued('gone', status: SyncStatus.pendingDelete)];
    server.instead = (request) =>
        request.startsWith('DELETE') ? jsonResponse({'error': 'not_found'}, 404) : null;

    expect((await online(() => SyncService().performFullSync('t'))).success, isTrue);
    expect(statuses(), isEmpty);
  });

  test('a creation whose answer got lost stays one transaction', () async {
    FakeSqflite.instance.transactions = [_queued('new')];
    server.instead = (request) {
      if (request != 'POST transactions') return null;
      server.serverIdsByLocalId['new'] = 'server-new';
      throw http.ClientException('timeout');
    };
    final sync = await online(() async => SyncService());
    await online(() => sync.performFullSync('t'));
    // As a download that did not wait for the upload would
    await OfflineStorageService().upsertTransactionFromServer(
      cachedTransaction().copyWith(id: 'server-new'),
    );
    expect(statuses(), hasLength(2));

    server.instead = null;
    await online(() => sync.performFullSync('t'));
    expect(statuses(), {'new': 'synced'});
    expect(server.serverIdsByLocalId, hasLength(1));
  });

  test('a sync during an upload waits for it instead of sending it again', () async {
    final isTaken = Completer<void>();
    server.instead = (request) async {
      if (request == 'POST transactions') await isTaken.future;
      return null;
    };
    await online(() async {
      final provider = TransactionsProvider()..setConnectivityService(FakeConnectivity());
      await create(provider);
      final syncing = provider.syncTransactions(accessToken: 't');
      await pumpEventQueue();
      expect(server.requests, ['POST transactions']);

      isTaken.complete();
      await syncing;
      await pumpEventQueue();
    });
    expect(server.requests.where((request) => request.startsWith('POST')), hasLength(1));
    expect(statuses().values, ['synced']);
  });

  test('a creation undone before its turn is not sent', () async {
    FakeSqflite.instance.transactions = [_queued('one'), _queued('two')];
    server.instead = (request) {
      FakeSqflite.instance.transactions.removeWhere((row) => row['local_id'] == 'two');
      return null;
    };
    await online(() => SyncService().performFullSync('t'));
    expect(server.serverIdsByLocalId.keys, ['one']);
  });

  test('a new transaction that got through takes the older ones along', () async {
    FakeSqflite.instance.transactions = [_queued('older')];
    await online(() async {
      final provider = TransactionsProvider()..setConnectivityService(FakeConnectivity());
      await create(provider);
      await pumpEventQueue(times: 100);
      expect(provider.offlineTransactions.every((t) => t.isSynced), isTrue);
    });
    expect(statuses().values.toSet(), {'synced'});
    expect(server.serverIdsByLocalId, hasLength(2));
  });

  group('deleting online', () {
    const rows = ['one', 'two', 'three'];

    Future<TransactionsProvider> deleteAll() => online(() async {
          final provider = TransactionsProvider()..setConnectivityService(FakeConnectivity());
          await provider.deleteMultipleTransactions(
            accessToken: 't',
            transactionIds: [for (final row in rows) 'server-$row'],
          );
          return provider;
        });

    setUp(() {
      FakeSqflite.instance.transactions = [
        for (final row in rows)
          {..._queued(row, status: SyncStatus.pendingDelete), 'sync_status': 'synced'},
      ];
    });

    test('waits for what the server gives no answer to, which can be undone', () async {
      server.instead = (request) => switch (request) {
            'DELETE server-one' => throw http.ClientException('refused'),
            'DELETE server-two' => http.Response('<html>', 502),
            _ => jsonResponse({'message': 'deleted'}),
          };
      final provider = await deleteAll();
      expect(provider.error, isNull);
      expect(statuses(), {'one': 'pending_delete', 'two': 'pending_delete'});

      expect(
        await provider.undoPendingTransaction(
          localId: 'one',
          syncStatus: SyncStatus.pendingDelete,
        ),
        isTrue,
      );
      server.instead = (_) => jsonResponse({'message': 'deleted'});
      server.requests.clear();
      await online(() => SyncService().syncPendingTransactions('t'));
      expect(server.requests, ['DELETE server-two']);
      expect(statuses(), {'one': 'synced'});
    });

    test('keeps what the server refuses, and drops what is gone already', () async {
      server.instead = (request) => switch (request) {
            'DELETE server-one' => jsonResponse({'error': 'No permission'}, 403),
            _ => jsonResponse({'error': 'not_found'}, 404),
          };
      final provider = await deleteAll();
      expect(provider.error, 'No permission');
      expect(statuses(), {'one': 'synced'});
    });
  });

  test('without a connection nothing is tried', () async {
    FakeSqflite.instance.transactions = [_queued('new')];
    await online(() async {
      final provider = TransactionsProvider()
        ..setConnectivityService(FakeConnectivity(isOnline: false));
      await provider.uploadPending(accessToken: 't');
    });
    expect(server.requests, isEmpty);
  });

  test('two forced loads during one lead to a single further download', () async {
    final provider = await online(() async => TransactionsProvider());
    final firstPage = Completer<void>();
    server.instead = (_) async {
      if (server.requests.length == 1) await firstPage.future;
      return null;
    };
    await online(() async {
      final loads = [
        for (var i = 0; i < 3; i++) provider.fetchTransactions(accessToken: 't', forceSync: true),
      ];
      await pumpEventQueue();
      expect(server.requests, ['GET transactions']);
      firstPage.complete();
      await Future.wait(loads);
    });
    expect(server.requests, ['GET transactions', 'GET transactions']);
  });
}
