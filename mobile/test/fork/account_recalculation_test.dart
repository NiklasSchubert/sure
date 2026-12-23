import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/account_recalculation.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';

import '../support/refused_connection.dart';

class _Accounts extends ChangeNotifier implements AccountsProvider {
  final fetches = <bool>[];
  bool loading = false;
  bool failsToLoad = false;
  String balance = 'old';

  @override
  bool get isLoading => loading;

  @override
  List<Account> get accounts => [
        for (final id in ['a', 'b'])
          Account(id: id, name: id, balance: balance, currency: 'EUR', accountType: 'depository'),
      ];

  void finishLoading() {
    loading = false;
    notifyListeners();
  }

  @override
  Future<bool> fetchAccounts({required String accessToken, bool forceSync = false}) async {
    fetches.add(forceSync);
    // The real one also answers true when it only has cached accounts
    if (!failsToLoad) balance = 'new';
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Unreachable extends RecalculationService {
  final ForkApiException failure;

  _Unreachable(this.failure);

  @override
  Future<RecalculationJob> fetchLatest({
    required String accessToken,
    required String accountId,
  }) =>
      Future.error(failure);
}

typedef _Job = ({String? id, String? status});

void main() {
  late Object refused;
  setUpAll(() async => refused = await refusedConnection());

  late _Accounts accounts;
  late List<String> requests;
  late List<_Job?> answers;
  late String? user;
  late bool answersBalance;
  late AccountRecalculations recalculations;

  const none = (id: null, status: null);
  const oldDone = (id: 'old', status: 'completed');
  const oldRunning = (id: 'old', status: 'syncing');
  const oldWaiting = (id: 'old', status: 'pending');
  const newWaiting = (id: 'new', status: 'pending');
  const newRunning = (id: 'new', status: 'syncing');
  const newDone = (id: 'new', status: 'completed');

  // Answers in turn, the last one for good. Null stands for a lost connection.
  http.Response answer(http.Request request) {
    if (!request.url.path.endsWith('/recalculation')) {
      if (!answersBalance) throw http.ClientException('offline');
      return http.Response(jsonEncode({'balance': 'new'}), 200);
    }
    requests.add(request.method);
    final job = answers.length > 1 ? answers.removeAt(0) : answers.single;
    if (job == null) throw http.ClientException('offline');
    return http.Response(
      jsonEncode({
        'id': job.id,
        'status': job.status,
        'in_progress': job.status == 'pending' || job.status == 'syncing',
      }),
      200,
    );
  }

  setUp(() {
    accounts = _Accounts();
    requests = [];
    user = 'user';
    answersBalance = true;
    recalculations = AccountRecalculations(
      accounts: accounts,
      signedInUser: () => user,
      service: RecalculationService(client: MockClient((request) async => answer(request))),
      pause: (_) async {},
    );
  });

  Future<void> settle() async {
    for (var turn = 0; turn < 2000; turn++) {
      await Future<void>.value();
    }
    await pumpEventQueue(times: 500);
  }

  Future<String> write([
    Future<String> Function()? request,
    Set<String> accountIds = const {'a'},
  ]) => recalculations.write(
        accessToken: 'token',
        accountIds: accountIds,
        request: request ?? () async => 'saved',
      );

  test('loads the accounts once the new job has ended', () async {
    answers = [oldDone, newWaiting, newRunning, newDone];

    expect(await write(), 'saved');
    expect(recalculations.stateOf('a'), RecalculationState.running);
    expect(accounts.fetches, isEmpty);

    await settle();
    expect(recalculations.stateOf('a'), isNull);
    expect(recalculations.revisionOf('a'), 1);
    expect(accounts.fetches, [true]);
    expect(requests, ['GET', 'GET', 'GET', 'GET']);
  });

  const thirdRunning = (id: 'third', status: 'syncing');
  const fourthWaiting = (id: 'fourth', status: 'pending');
  const fourthDone = (id: 'fourth', status: 'completed');
  const thirdWaiting = (id: 'third', status: 'pending');
  const thirdDone = (id: 'third', status: 'completed');

  // Each may have read the entries before the change was saved
  for (final (name, before, seen) in [
    ('was running before the change', oldRunning, [oldRunning, oldDone]),
    ('first shows up running', oldDone, [newRunning, newDone]),
    ('first shows up finished', oldDone, [newDone]),
    ('waited before the change and ran after it', oldWaiting, [oldRunning, oldDone]),
  ]) {
    test('asks for another one when the job $name', () async {
      answers = [before, ...seen, thirdWaiting, thirdDone];

      await write();
      await settle();

      expect(requests, ['GET', for (final _ in seen) 'GET', 'POST', 'GET']);
      expect(accounts.fetches, [true]);
      expect(recalculations.stateOf('a'), isNull);
    });
  }

  test('asks again when it only got a job that already ran', () async {
    answers = [oldDone, newDone, thirdRunning, thirdDone, fourthWaiting, fourthDone];

    await write();
    await settle();

    expect(requests, ['GET', 'GET', 'POST', 'GET', 'POST', 'GET']);
    expect(recalculations.stateOf('a'), isNull);
  });

  test('keeps the mark when the new balance did not arrive', () async {
    accounts.failsToLoad = true;
    answers = [oldDone, newWaiting, newDone];
    await write();
    await settle();
    expect(accounts.fetches, [true]);
    expect(recalculations.stateOf('a'), RecalculationState.overdue);

    accounts.failsToLoad = false;
    answersBalance = false;
    answers = [newDone, thirdWaiting, thirdDone];
    await write();
    await settle();
    expect(recalculations.stateOf('a'), RecalculationState.overdue);
  });

  test('follows every account a change touches', () async {
    answers = [oldDone, oldDone, newWaiting, newWaiting, newDone];

    await write(null, {'a', 'b'});
    expect(recalculations.stateOf('a'), RecalculationState.running);
    expect(recalculations.stateOf('b'), RecalculationState.running);

    await settle();
    expect(recalculations.stateOf('a'), isNull);
    expect(recalculations.stateOf('b'), isNull);
    expect(accounts.fetches, [true, true]);
  });

  test('a job that still waited reads the change', () async {
    answers = [oldWaiting, oldWaiting, oldRunning, oldDone];

    await write();
    await settle();

    expect(requests, isNot(contains('POST')));
    expect(accounts.fetches, [true]);
  });

  test('a change that needs no recalculation is done at once', () async {
    for (final before in [oldDone, none]) {
      answers = [before];
      await write();
      await settle();
      expect(recalculations.stateOf('a'), isNull);
    }
  });

  test('says when the job failed or takes too long', () async {
    for (final last in [(id: 'new', status: 'failed'), newRunning, null]) {
      answers = [oldDone, newWaiting, last];
      await write();
      await settle();
      expect(recalculations.stateOf('a'), RecalculationState.overdue);
    }
    expect(accounts.fetches, isEmpty);
  });

  test('a restart clears an overdue balance', () async {
    answers = [oldDone, newWaiting, (id: 'new', status: 'failed')];
    await write();
    await settle();

    answers = [thirdWaiting, thirdDone];
    await recalculations.restart(accessToken: 'token', accountId: 'a');
    await settle();

    expect(recalculations.stateOf('a'), isNull);
    expect(accounts.fetches, [true]);
  });

  test('follows the full job that a running one starts at its end', () async {
    answers = [oldRunning, oldRunning, newWaiting, newRunning, newDone];

    await write();
    await settle();

    expect(requests, isNot(contains('POST')));
    expect(accounts.fetches, [true]);
    expect(recalculations.stateOf('a'), isNull);
  });

  test('a change that needs no job does not settle an earlier one that failed', () async {
    const newFailed = (id: 'new', status: 'failed');
    answers = [oldDone, newWaiting, newFailed];
    await write();
    await settle();
    expect(recalculations.unsettledAccountIds, {'a'});

    answers = [newFailed, newFailed, thirdWaiting, thirdDone];
    await write();
    await settle();

    expect(requests.where((method) => method == 'POST'), hasLength(1));
    expect(recalculations.unsettledAccountIds, isEmpty);
  });

  test('recalculates after a change that is already saved', () async {
    answers = [newWaiting, newDone];
    await recalculations.recalculate(accessToken: 'token', accountIds: {'a'});
    expect(recalculations.stateOf('a'), RecalculationState.running);
    await settle();

    expect(requests, ['POST', 'GET']);
    expect(recalculations.stateOf('a'), isNull);
    expect(accounts.fetches, [true]);
  });

  test('marks a balance that could not be recalculated, unless the server never can', () async {
    answers = [null];
    await recalculations.recalculate(accessToken: 'token', accountIds: {'a'});
    expect(recalculations.stateOf('a'), RecalculationState.overdue);

    final onOldServer = AccountRecalculations(
      accounts: accounts,
      signedInUser: () => user,
      service: RecalculationService(client: MockClient((_) async => http.Response('', 404))),
    );
    await onOldServer.recalculate(accessToken: 'token', accountIds: {'a'});
    expect(onOldServer.stateOf('a'), isNull);
  });

  test('sends nothing without a connection', () async {
    answers = [null];
    var isSent = false;

    await expectLater(
      write(() async {
        isSent = true;
        return '';
      }),
      throwsA(isA<ForkApiException>()),
    );
    expect(isSent, isFalse);
    expect(recalculations.stateOf('a'), isNull);
  });

  test('a refused change is passed on and followed by nothing', () async {
    answers = [oldDone];

    await expectLater(
      write(() => throw const ForkApiException(422)),
      throwsA(isA<ForkApiException>()),
    );
    expect(recalculations.stateOf('a'), isNull);
    expect(requests, ['GET']);
  });

  for (final failure in [
    const ForkApiException(null),
    const ForkApiException.neverSent(isWrite: false),
  ]) {
    test('a change that waits for an answer was never sent: ${failure.wasNeverSent}', () async {
      recalculations = AccountRecalculations(
        accounts: accounts,
        signedInUser: () => user,
        service: _Unreachable(failure),
      );
      await expectLater(
        write(() => fail('sent')),
        throwsA(isA<ForkApiException>().having((e) => e.isUnsentWrite, 'isUnsentWrite', isTrue)),
      );
    });
  }

  test('goes on asking about a saved change while the server is off', () async {
    answers = [oldDone, newWaiting, newDone];
    var asked = 0;
    recalculations = AccountRecalculations(
      accounts: accounts,
      signedInUser: () => user,
      service: RecalculationService(
        client: MockClient((request) async => ++asked == 2 ? throw refused : answer(request)),
      ),
      pause: (_) async {},
    );
    await write();
    await settle();
    expect(asked, greaterThan(2));
    expect(recalculations.stateOf('a'), isNull);
  });

  test('a lost answer is told, and the old job proves nothing', () async {
    answers = [oldDone];

    await expectLater(
      write(() => throw const ForkApiException(null)),
      throwsA(isA<UnconfirmedWriteException>()),
    );
    await settle();
    expect(recalculations.stateOf('a'), RecalculationState.overdue);

    answers = [oldDone, oldDone, newWaiting, newDone];
    await expectLater(
      write(() => throw const ForkApiException(503)),
      throwsA(isA<UnconfirmedWriteException>()),
    );
    await settle();
    expect(recalculations.stateOf('a'), isNull);
  });

  test('waits for an account load that began before the balance was new', () async {
    accounts.loading = true;
    answers = [oldDone, newWaiting, newDone];

    await write();
    await settle();
    expect(accounts.fetches, isEmpty);
    expect(recalculations.stateOf('a'), RecalculationState.running);

    accounts.finishLoading();
    await settle();
    expect(accounts.fetches, [true]);
    expect(recalculations.stateOf('a'), isNull);
  });

  test('loads nothing once the user has signed out', () async {
    answers = [oldDone, newWaiting, newDone];

    await write();
    user = null;
    await settle();

    expect(accounts.fetches, isEmpty);
    expect(recalculations.stateOf('a'), isNull);
  });

  test('a second change takes over', () async {
    answers = [oldDone, newWaiting];
    await write();
    answers = [newWaiting, newWaiting, thirdWaiting, thirdWaiting, thirdDone];
    await write();
    await settle();

    expect(recalculations.stateOf('a'), isNull);
    expect(recalculations.revisionOf('a'), 1);
    expect(accounts.fetches, [true]);
  });
}
