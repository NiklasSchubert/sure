import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/sync_queue.dart';
import 'package:sure_mobile/services/sync_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<({SyncRequest request, Completer<SyncResult> answer})> runs;
  late List<bool> busyAtChange;
  late SyncQueue queue;

  setUp(() {
    Session.reset();
    runs = [];
    busyAtChange = [];
    queue = SyncQueue(
      run: (request) async {
        final answer = Completer<SyncResult>();
        runs.add((request: request, answer: answer));
        return SyncOutcome(request: request, transactions: await answer.future);
      },
      onChanged: () => busyAtChange.add(queue.isBusy),
    );
  });

  void finish(int run, {bool success = true}) =>
      runs[run].answer.complete(SyncResult(success: success, error: success ? null : 'run $run'));

  test('what is asked for during a run shares exactly one more', () async {
    final first = queue.add(const SyncRequest.transactions('t'));
    final later = [
      for (var i = 0; i < 4; i++) queue.add(const SyncRequest.transactions('t')),
    ];
    var isLaterDone = false;
    unawaited(later.first.then((_) => isLaterDone = true));
    expect(runs, hasLength(1));

    finish(0);
    expect((await first).ofTransactions.success, isTrue);
    await pumpEventQueue();
    expect(isLaterDone, isFalse, reason: 'The first run may be older than their change');
    expect(runs, hasLength(2));

    finish(1, success: false);
    for (final outcome in await Future.wait(later)) {
      expect(outcome.ofTransactions.error, 'run 1');
    }
    await pumpEventQueue();
    expect(runs, hasLength(2));
    expect(busyAtChange, [true, true, false]);
  });

  test('a run that throws fails for its callers only', () async {
    final first = queue.add(const SyncRequest.transactions('t'));
    final second = queue.add(const SyncRequest.transactions('t'));

    runs[0].answer.completeError(StateError('broken'));
    expect((await first).ofTransactions.success, isFalse);
    finish(1);
    expect((await second).ofTransactions.success, isTrue);
  });

  group('a shared run', () {
    Future<SyncRequest> joined(SyncRequest one, SyncRequest other) async {
      unawaited(queue.add(const SyncRequest.uploads('t')));
      unawaited(queue.add(one));
      unawaited(queue.add(other));
      finish(0);
      await pumpEventQueue();
      return runs[1].request;
    }

    test('uses the newest token', () async {
      const older = SyncRequest.transactions('old');
      expect((await joined(older, const SyncRequest.transactions('new'))).accessToken, 'new');
    });

    test('stays with an account both want', () async {
      const account = SyncRequest.transactions('t', accountId: 'a');
      expect((await joined(account, account)).accountId, 'a');
    });

    test('loads all accounts for two different ones', () async {
      final request = await joined(
        const SyncRequest.transactions('t', accountId: 'a'),
        const SyncRequest.transactions('t', accountId: 'b'),
      );
      expect(request.accountId, isNull);
      expect(request.downloadsTransactions, isTrue);
    });

    test('downloads when only one of them does', () async {
      const account = SyncRequest.transactions('t', accountId: 'a');
      final request = await joined(account, const SyncRequest.uploads('t'));
      expect((request.downloadsTransactions, request.accountId), (true, 'a'));
      expect(request.downloadsAccounts, isFalse);
    });

    test('loads everything when one of them does', () async {
      const account = SyncRequest.transactions('t', accountId: 'a');
      final request = await joined(const SyncRequest.everything('t'), account);
      expect((request.accountId, request.downloadsAccounts), (null, true));
    });
  });

  group('signing out', () {
    test('ends what still waits, and the next user gets a run of their own', () async {
      final running = queue.add(const SyncRequest.transactions('anna'));
      final waiting = queue.add(const SyncRequest.transactions('anna'));
      await Session.end();
      Session.follow(user: null, tokens: null, apiKey: 'ben', isResumed: false);
      final next = queue.add(const SyncRequest.transactions('ben'));

      expect((await waiting).isSignedOut, isTrue);
      expect(runs, hasLength(1));
      finish(0);
      await running;
      await pumpEventQueue();
      expect(runs.last.request.accessToken, 'ben');
      finish(1);
      expect((await next).ofTransactions.success, isTrue);
    });

    test('starts nothing for a user who is gone', () async {
      final running = queue.add(const SyncRequest.transactions('anna'));
      final waiting = queue.add(const SyncRequest.transactions('anna'));
      await Session.end();
      finish(0);
      await running;

      final outcome = await waiting;
      expect(outcome.isSignedOut, isTrue);
      expect(outcome.ofTransactions.success, isFalse);
      expect(outcome.ofEverything.success, isFalse);
      expect(outcome.ofUploads.success, isFalse);
      expect(runs, hasLength(1));
    });
  });
}
