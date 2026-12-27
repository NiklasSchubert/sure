import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sure_mobile/fork/account_recalculation.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/automatic_import.dart';
import 'package:sure_mobile/fork/import_follower.dart';

import 'support/account_entries_harness.dart';
import 'support/automatic_import_fixtures.dart';

import '../support/refused_connection.dart';

void main() {
  late Object refused;
  setUpAll(() async => refused = await refusedConnection());

  late List<String> statuses;
  late List<String> refreshes;
  late AccountServer server;
  late ImportFollower follower;
  late Duration waited;

  /// The time stands still from then on.
  late Duration patience;
  String? user;
  http.Response? Function(http.Request request)? intercept;

  setUp(() {
    statuses = ['importing'];
    refreshes = [];
    waited = Duration.zero;
    patience = const Duration(days: 1);
    user = 'user';
    intercept = null;
    server = AccountServer((request) {
      final answer = intercept?.call(request);
      if (answer != null) return answer;
      final status = statuses.length > 1 ? statuses.removeAt(0) : statuses.single;
      return jsonResponse({'data': importJson(status: status)});
    });
    follower = ImportFollower(
      service: AutomaticImportService(client: server.client),
      recalculations: server.recalculations,
      signedInUser: () => user,
      newAccessToken: () async => 'new token',
      refreshRecords: (token) async => refreshes.add('labels'),
      refreshTransactions: (token, result) async =>
          refreshes.add('transactions since ${result.startDate?.year} with $token'),
      pause: (duration) {
        waited += duration;
        return waited < patience ? Future.value() : Completer<void>().future;
      },
    );
  });

  Future<void> publish() => follower.publish(accessToken: 'token', id: 'imp');

  test('refreshes everything only once the import is complete', () async {
    final seen = <ImportStatus?>[];
    follower.addListener(() {
      final status = follower.latestOf('imp')?.status;
      if (seen.lastOrNull != status) seen.add(status);
      if (status == ImportStatus.importing) expect(refreshes, isEmpty);
    });
    statuses = ['importing', 'importing', 'importing', 'complete'];

    await publish();
    expect(follower.isFollowing('imp'), isTrue);
    await pumpEventQueue();

    expect(seen, [ImportStatus.importing, ImportStatus.complete]);
    expect(waited, const Duration(seconds: 6));
    const transactions = 'transactions since 2024 with token';
    expect(refreshes, ['labels', transactions, transactions]);
    expect(follower.isFollowing('imp'), isFalse);
    expect(follower.isRefreshing(follower.latestOf('imp')!), isFalse);
  });

  test('is still refreshing while balances are calculated', () async {
    statuses = ['complete'];
    server.recalculationStatus = 'syncing';

    await publish();
    await pumpEventQueue();

    final import = follower.latestOf('imp')!;
    expect(server.recalculations.stateOf('acc'), RecalculationState.running);
    expect(follower.isRefreshing(import), isTrue);
    expect(refreshes, hasLength(2));
  });

  test('says when balances could not be updated', () async {
    statuses = ['complete'];
    server.recalculationStatus = 'failed';

    await publish();
    await pumpEventQueue();

    final import = follower.latestOf('imp')!;
    expect(follower.isRefreshing(import), isFalse);
    expect(follower.hasOutdatedBalances(import), isTrue);
  });

  test('a failed import refreshes nothing', () async {
    statuses = ['importing', 'failed'];

    await publish();
    await pumpEventQueue();

    expect(follower.latestOf('imp')?.status, ImportStatus.failed);
    expect(follower.isFollowing('imp'), isFalse);
    expect(refreshes, isEmpty);
  });

  test('follows an import whose publishing lost its answer', () async {
    intercept = (request) =>
        request.method == 'POST' ? throw http.ClientException('gone') : null;
    statuses = ['importing', 'complete'];

    await publish();
    await pumpEventQueue();

    expect(follower.latestOf('imp')?.status, ImportStatus.complete);
  });

  test('a publishing that never arrived is a failure', () async {
    intercept = (request) =>
        request.method == 'POST' ? throw http.ClientException('gone') : null;
    statuses = ['pending'];

    await expectLater(publish(), throwsA(isA<ForkApiException>()));
    expect(follower.isFollowing('imp'), isFalse);
  });

  test('a publishing that was never sent is not asked about', () async {
    intercept = (_) => throw refused;

    await expectLater(
      publish(),
      throwsA(isA<ForkApiException>().having((e) => e.isUnsentWrite, 'isUnsentWrite', isTrue)),
    );
    expect(server.requests, hasLength(1));
  });

  test('a refusal is not asked about again', () async {
    intercept = (_) => jsonResponse({'error': 'forbidden'}, 403);

    await expectLater(publish(), throwsA(isA<ForkApiException>()));
    expect(server.requests, hasLength(1));
  });

  test('bridges an outage and an expired token', () async {
    final answers = [
      () => throw http.ClientException('gone'),
      () => jsonResponse({'error': 'unauthorized'}, 401),
    ];
    intercept = (request) =>
        request.method == 'GET' && answers.isNotEmpty ? answers.removeAt(0)() : null;
    statuses = ['importing', 'complete'];

    await publish();
    await pumpEventQueue();

    expect(refreshes, contains('transactions since 2024 with new token'));
  });

  test('goes on asking once a minute after ten minutes', () async {
    var polls = 0;
    intercept = (request) {
      if (request.method != 'GET') return null;
      polls++;
      final isDone = waited > const Duration(minutes: 13);
      return jsonResponse({'data': importJson(status: isDone ? 'complete' : 'importing')});
    };

    await publish();
    await pumpEventQueue(times: 2000);

    expect(waited, const Duration(minutes: 14));
    expect(polls, lessThan(130));
    expect(follower.isOverdue('imp'), isFalse);
    expect(refreshes.where((refresh) => refresh == 'labels'), hasLength(1));
  });

  test('notices later that a publishing without an answer has arrived', () async {
    var hasArrived = false;
    intercept = (request) => !hasArrived ? throw http.ClientException('offline') : null;
    patience = const Duration(minutes: 5);
    await expectLater(publish(), throwsA(isA<ForkApiException>()));
    expect(follower.isFollowing('imp'), isFalse);

    statuses = ['importing', 'complete'];
    hasArrived = true;
    await pumpEventQueue();

    expect(refreshes.where((refresh) => refresh == 'labels'), hasLength(1));
  });

  test('stops waiting for a publishing that never arrived', () async {
    intercept = (request) => request.method == 'POST' ? throw http.ClientException('gone') : null;
    statuses = ['pending'];

    await expectLater(publish(), throwsA(isA<ForkApiException>()));
    await pumpEventQueue(times: 500);

    expect(waited, const Duration(minutes: 2));
    expect(refreshes, isEmpty);
  });

  test('refreshes when a list or a screen shows an import as done, once', () async {
    AutomaticImport import(String status) => AutomaticImport.fromJson(importJson(status: status));
    statuses = ['complete'];

    await follower.catchUp(accessToken: 'token', listed: import('complete'));
    follower.followIfUnfinished(accessToken: 'token', import: import('complete'));
    await pumpEventQueue();
    expect(refreshes, isEmpty, reason: 'It was done before the app knew it');

    await follower.catchUp(accessToken: 'token', listed: import('pending'));
    expect(refreshes, isEmpty);
    await follower.catchUp(accessToken: 'token', listed: import('complete'));
    await pumpEventQueue();
    expect(refreshes.where((refresh) => refresh == 'labels'), hasLength(1));

    await follower.catchUp(accessToken: 'token', listed: import('complete'));
    await follower.catchUp(accessToken: 'token', listed: import('importing'));
    follower.followIfUnfinished(accessToken: 'token', import: import('complete'));
    await pumpEventQueue();
    expect(refreshes.where((refresh) => refresh == 'labels'), hasLength(1));
  });

  test('refreshes for an import that ended between the list and the question', () async {
    statuses = ['complete'];
    final listed = AutomaticImport.fromJson(importJson(status: 'importing'));

    await follower.catchUp(accessToken: 'token', listed: listed);
    await pumpEventQueue();

    expect(refreshes, contains('labels'));
  });

  test('refreshes for a failed import that saved its transactions', () async {
    intercept = (request) => request.method == 'GET'
        ? jsonResponse({'data': importJson(status: 'failed', isDataCommitted: true)})
        : null;

    await publish();
    await pumpEventQueue();

    expect(refreshes, contains('labels'));
  });

  test('stops when the user signs out', () async {
    statuses = ['importing', 'complete'];
    final signsOut = follower.publish(accessToken: 'token', id: 'imp');
    await signsOut;
    user = null;
    await pumpEventQueue();

    expect(refreshes, isEmpty);
    expect(follower.latestOf('imp'), isNull);
  });

  group('undoing', () {
    AutomaticImport imported() => AutomaticImport.fromJson(importJson(status: 'complete'));
    Future<void> revert() => follower.revert(accessToken: 'token', import: imported());

    test('refreshes the app once the server is done', () async {
      statuses = ['reverting', 'reverting', 'pending'];
      await revert();
      expect(refreshes, isEmpty);
      await pumpEventQueue();

      expect(refreshes, contains('labels'));
      expect(refreshes, contains('transactions since 2024 with token'));
    });

    test('does not refresh when it failed', () async {
      statuses = ['reverting', 'revert_failed'];
      await revert();
      await pumpEventQueue();

      expect(follower.latestOf('imp')?.status, ImportStatus.revertFailed);
      expect(refreshes, isEmpty);
    });

    test('asks what became of it when the answer gets lost', () async {
      statuses = ['pending'];
      intercept = (request) =>
          request.method == 'POST' ? throw http.ClientException('gone') : null;
      await revert();
      await pumpEventQueue();

      expect(refreshes, contains('labels'));
    });

    test('says so when it never began', () async {
      statuses = ['complete'];
      intercept = (request) =>
          request.method == 'POST' ? throw http.ClientException('gone') : null;

      await expectLater(revert(), throwsA(isA<ForkApiException>()));
      expect(refreshes, isEmpty);
    });
  });
}
