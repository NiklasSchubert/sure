import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';

class _FakeService implements BankSyncService {
  PresenceSyncResult result;
  final forcedFlags = <bool>[];
  Completer<void>? gate;
  int pollsUntilTerminal = 1;
  int polls = 0;

  _FakeService(this.result);

  int get requests => forcedFlags.length;

  @override
  Future<PresenceSyncResult> requestPresenceSync({required String accessToken, bool force = false}) async {
    forcedFlags.add(force);
    await gate?.future;
    return result;
  }

  @override
  Future<bool?> isSyncTerminal({required String accessToken, required String syncId}) async {
    polls++;
    return polls >= pollsUntilTerminal;
  }
}

void main() {
  final start = DateTime(2026, 12, 1, 12);
  const started = PresenceSyncStarted(syncId: 's1', retryAfter: Duration(minutes: 30));

  late _FakeService service;
  late int dataRefreshes;
  late bool isOnline;
  late Duration elapsed;

  // Disposed by each test itself: testWidgets fails on timers still pending
  // when the body ends, before any tearDown runs.
  BankSyncController createController() => BankSyncController(
        service: service,
        accessToken: () async => 't',
        refreshData: () async => dataRefreshes++,
        isOnline: () => isOnline,
        now: () => start.add(elapsed),
      );

  // testWidgets runs in fake time, so pumping fires timers without waiting
  Future<void> advance(WidgetTester tester, Duration duration) async {
    elapsed += duration;
    await tester.pump(duration);
  }

  setUp(() {
    dataRefreshes = 0;
    isOnline = true;
    elapsed = Duration.zero;
  });

  testWidgets('asks again once the server says the next fetch is due', (tester) async {
    service = _FakeService(const PresenceSyncFresh(
      lastSyncAge: Duration(minutes: 20),
      retryAfter: Duration(minutes: 10),
    ));
    final controller = createController();

    controller.onAppActive();
    await tester.pump();
    expect(controller.lastSyncedAt, start.subtract(const Duration(minutes: 20)));

    await advance(tester, const Duration(minutes: 9));
    expect(service.requests, 1);
    await advance(tester, const Duration(minutes: 1));
    expect(service.requests, 2);
    expect(service.forcedFlags, [false, false]);

    controller.dispose();
  });

  testWidgets('waits at least 30 seconds before asking again', (tester) async {
    service = _FakeService(const PresenceSyncFresh(lastSyncAge: Duration.zero, retryAfter: Duration.zero));
    final controller = createController();

    controller.onAppActive();
    await advance(tester, const Duration(seconds: 29));
    expect(service.requests, 1);
    await advance(tester, const Duration(seconds: 1));
    expect(service.requests, 2);

    controller.dispose();
  });

  testWidgets('stops asking while the app is in the background', (tester) async {
    service = _FakeService(const PresenceSyncFresh(
      lastSyncAge: Duration.zero,
      retryAfter: Duration(minutes: 10),
    ));
    final controller = createController();

    controller.onAppActive();
    await tester.pump();
    controller.onAppInactive();
    await advance(tester, const Duration(hours: 1));

    expect(service.requests, 1);
    controller.dispose();
  });

  testWidgets('never sends a second request while one is in flight', (tester) async {
    service = _FakeService(const PresenceSyncUnavailable('no_public_ip'))..gate = Completer();
    final controller = createController();

    controller.onAppActive();
    controller.onAppActive();
    controller.refresh();
    await tester.pump();
    expect(service.requests, 1);

    service.gate?.complete();
    await tester.pump();
    controller.refresh();
    await tester.pump();
    expect(service.forcedFlags, [false, true]);

    controller.dispose();
  });

  testWidgets('loads the new data once the sync is done', (tester) async {
    service = _FakeService(started)..pollsUntilTerminal = 3;
    final controller = createController();
    bool? hasFreshData;

    controller.refresh().then((value) => hasFreshData = value);
    await tester.pump();
    expect(controller.isSyncing, isTrue);

    await advance(tester, const Duration(seconds: 4));
    expect(dataRefreshes, 0);

    await advance(tester, const Duration(seconds: 2));
    expect(dataRefreshes, 1);
    expect(controller.isSyncing, isFalse);
    expect(controller.lastSyncedAt, start.add(const Duration(seconds: 6)));
    expect(hasFreshData, isTrue);
    expect(service.forcedFlags, [true]);

    controller.dispose();
  });

  testWidgets('gives up polling after 90 seconds and loads anyway', (tester) async {
    service = _FakeService(started)..pollsUntilTerminal = 1000;
    final controller = createController();

    controller.onAppActive();
    await advance(tester, const Duration(seconds: 89));
    expect(dataRefreshes, 0);

    await advance(tester, const Duration(seconds: 1));
    expect(service.polls, 45);
    expect(dataRefreshes, 1);
    expect(controller.isSyncing, isFalse);

    controller.dispose();
  });

  testWidgets('schedules nothing when the server cannot sync', (tester) async {
    service = _FakeService(const PresenceSyncUnavailable('no_enable_banking_connection'));
    final controller = createController();

    controller.onAppActive();
    await advance(tester, const Duration(hours: 2));

    expect(service.requests, 1);
    expect(controller.lastSyncedAt, isNull);
    controller.dispose();
  });

  testWidgets('does not ask while offline', (tester) async {
    service = _FakeService(started);
    isOnline = false;
    final controller = createController();

    controller.onAppActive();
    await tester.pump();

    expect(service.requests, 0);
    controller.dispose();
  });
}
