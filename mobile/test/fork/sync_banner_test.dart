import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/downloaded_accounts.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/sync_banner.dart';
import 'package:sure_mobile/fork/sync_banner_controller.dart';
import 'package:sure_mobile/fork/sync_queue.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_button.dart';

import '../support/fake_sqflite.dart';
import '../support/taps.dart';
import '../support/transaction_edit_fixtures.dart';
import 'support/transfer_fixtures.dart' show FakeAccountsProvider, account;

const _everything = SyncRequest.everything('t');
final _worked = SyncResult(success: true);
final _broken = SyncResult(success: false, error: 'Network error');

class _FakeSync extends ChangeNotifier implements SyncService {
  @override
  bool isSyncing = false;
  @override
  SyncOutcome? lastOutcome;
  @override
  DateTime? lastSyncTime;

  void start() {
    isSyncing = true;
    notifyListeners();
  }

  void finish({SyncRequest request = _everything, SyncResult? uploads, SyncResult? download}) {
    isSyncing = false;
    lastOutcome = SyncOutcome(
      request: request,
      deletions: _worked,
      uploads: uploads ?? _worked,
      transactions: request.downloadsTransactions ? download ?? _worked : null,
      accounts: request.downloadsAccounts ? _worked : null,
    );
    notifyListeners();
  }

  void endSignedOut() {
    isSyncing = false;
    lastOutcome = const SyncOutcome.signedOut(_everything);
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Connection extends ChangeNotifier implements ConnectivityService {
  @override
  bool isOnline = true;
  @override
  bool get isOffline => !isOnline;

  void change({required bool isOnline}) {
    this.isOnline = isOnline;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Accounts extends FakeAccountsProvider {
  _Accounts() : super([account('checking')]);

  @override
  bool hasLoadFailed = false;
  @override
  bool needsReload = false;
  @override
  bool isLoading = false;
  @override
  String? errorMessage;

  void change(void Function() change) {
    change();
    notifyListeners();
  }
}

class _Cache extends ChangeNotifier {
  void hold(List<SyncStatus> statuses) {
    FakeSqflite.instance.transactions = [
      for (final (index, status) in statuses.indexed)
        {
          ...cachedTransaction().copyWith(localId: 'local-$index', syncStatus: status).toDatabaseMap(),
          if (status != SyncStatus.pendingDelete) 'server_id': null,
        },
    ];
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeSync sync;
  late _Connection connection;
  late _Cache cache;
  late _Accounts accounts;
  late SyncBannerController controller;
  late SurePullClock surePull;
  late List<Completer<void>> syncs;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    Session.reset();
    DownloadedAccounts.instance.add(null);
    sync = _FakeSync();
    connection = _Connection();
    cache = _Cache();
    accounts = _Accounts();
    syncs = [];
    controller = SyncBannerController(
      sync: sync,
      connectivity: connection,
      transactions: cache,
      accounts: accounts,
      syncEverything: () {
        final syncing = Completer<void>.sync();
        syncs.add(syncing);
        return syncing.future;
      },
    );
    surePull = SurePullClock(sync);
  });

  tearDown(() {
    controller.dispose();
    surePull.dispose();
  });

  Future<void> pumpBanner(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    ThemeData? theme,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: controller),
          ChangeNotifierProvider.value(value: surePull),
        ],
        child: MaterialApp(
          theme: theme ?? SureTheme.light,
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(body: WithSyncBanner(child: Text('the tab'))),
        ),
      ),
    );
    await tester.pump();
  }

  // The spinner of a running sync never settles
  Future<void> slide(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> outlast(WidgetTester tester, Duration duration) async {
    await tester.pump(duration);
    await slide(tester);
  }

  double height(WidgetTester tester) => tester.getSize(find.byType(SyncBanner)).height;

  /// What a sync the user asked for reports before it ends.
  Future<void> finishUserSync(WidgetTester tester, {SyncResult? download}) async {
    sync.start();
    sync.finish(download: download);
    syncs.last.complete();
    await slide(tester);
  }

  group('a sync the user asked for', () {
    testWidgets('shows at once, says that it worked, and goes away', (tester) async {
      await pumpBanner(tester);
      expect(height(tester), 0);

      unawaited(controller.syncNow());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final halfway = height(tester);
      await slide(tester);
      expect(find.text('Syncing…'), findsOneWidget);
      expect(halfway, allOf(greaterThan(0), lessThan(height(tester))));

      await finishUserSync(tester);
      expect(find.text('Synced'), findsOneWidget);
      expect(find.text('Syncing…'), findsNothing);

      await outlast(tester, SyncBannerController.syncedTime);
      expect(find.text('Synced'), findsNothing);
      expect(height(tester), 0);
    });

    testWidgets('never claims success after a failure and offers another try', (tester) async {
      await pumpBanner(tester);
      unawaited(controller.syncNow());
      await finishUserSync(tester, download: _broken);
      await outlast(tester, const Duration(minutes: 5));
      expect(find.text('Sync failed'), findsOneWidget);
      expect(find.text('Synced'), findsNothing);

      await tapControl(tester, find.text('Try Again'));
      await tester.pump();
      expect(syncs, hasLength(2));
      expect(find.text('Syncing…'), findsOneWidget);
      await finishUserSync(tester);
      expect(find.text('Synced'), findsOneWidget);
      await outlast(tester, SyncBannerController.syncedTime);
    });

    testWidgets('has failed when it could not even begin, or threw', (tester) async {
      await pumpBanner(tester);
      unawaited(controller.syncNow());
      syncs.last.complete();
      await slide(tester);
      expect(find.text('Sync failed'), findsOneWidget);

      unawaited(controller.follow(() async => throw StateError('broken')));
      await slide(tester);
      expect(find.text('Sync failed'), findsOneWidget);
    });

    testWidgets('runs once for two taps', (tester) async {
      await pumpBanner(tester);
      unawaited(controller.syncNow());
      unawaited(controller.syncNow());
      expect(syncs, hasLength(1));
      syncs.last.complete();
      await slide(tester);
    });
  });

  group('a sync in the background', () {
    testWidgets('that ends soon says nothing', (tester) async {
      await pumpBanner(tester);
      sync.start();
      await outlast(tester, const Duration(seconds: 2));
      expect(height(tester), 0);
      sync.finish();
      await outlast(tester, const Duration(seconds: 5));
      expect(height(tester), 0);
    });

    testWidgets('that takes long shows up', (tester) async {
      await pumpBanner(tester);
      sync.start();
      await outlast(tester, SyncBannerController.quietTime);
      expect(find.text('Syncing…'), findsOneWidget);
      sync.finish();
      await slide(tester);
      expect(find.text('Synced'), findsOneWidget);
      await outlast(tester, SyncBannerController.syncedTime);
      expect(height(tester), 0);
    });

    testWidgets('that failed says so until the same is loaded', (tester) async {
      await pumpBanner(tester);
      sync.finish(request: const SyncRequest.transactions('t'), download: _broken);
      await slide(tester);
      expect(find.text('Sync failed'), findsOneWidget);

      sync.finish(request: const SyncRequest.uploads('t'));
      sync.finish(request: const SyncRequest.transactions('t', accountId: 'a'));
      await slide(tester);
      expect(find.text('Sync failed'), findsOneWidget);

      sync.finish(request: const SyncRequest.transactions('t'));
      await slide(tester);
      expect(height(tester), 0);
    });

    testWidgets('that the sign-out ended is no failure', (tester) async {
      await pumpBanner(tester);
      sync.start();
      sync.endSignedOut();
      await slide(tester);
      expect(height(tester), 0);
    });
  });

  group('accounts that failed to load', () {
    testWidgets('say so until they are loaded', (tester) async {
      await pumpBanner(tester);
      accounts.change(() => accounts.hasLoadFailed = true);
      await slide(tester);
      expect(find.text('Sync failed'), findsOneWidget);

      unawaited(controller.syncNow());
      await finishUserSync(tester);
      expect(find.text('Sync failed'), findsOneWidget);
      expect(find.text('Synced'), findsNothing);

      accounts.change(() => accounts.hasLoadFailed = false);
      await slide(tester);
      expect(height(tester), 0);
    });

    testWidgets('are left to the dashboard when it has nothing else to show', (tester) async {
      await pumpBanner(tester);
      accounts.accounts = [];
      accounts.change(() => accounts
        ..isLoading = true
        ..hasLoadFailed = true);
      sync.finish(download: _broken);
      await slide(tester);
      expect(height(tester), 0);

      accounts.change(() => accounts
        ..isLoading = false
        ..errorMessage = 'Network error');
      await slide(tester);
      expect(height(tester), 0);
    });

    testWidgets('are loaded when the app comes back', (tester) async {
      accounts.needsReload = true;
      unawaited(controller.catchUp());
      await tester.pump();
      expect(syncs, hasLength(1));
    });
  });

  group('unsent changes', () {
    testWidgets('are named once they wait for a while, with a way to send them', (tester) async {
      await pumpBanner(tester);
      cache.hold([SyncStatus.pending, SyncStatus.pendingDelete, SyncStatus.synced]);
      await outlast(tester, const Duration(seconds: 1));
      expect(height(tester), 0);

      await outlast(tester, SyncBannerController.quietTime);
      expect(find.text('2 changes not sent yet'), findsOneWidget);

      await tapControl(tester, find.text('Sync'));
      await tester.pump();
      expect(syncs, hasLength(1));
      cache.hold([]);
      await finishUserSync(tester);
      expect(find.text('Synced'), findsOneWidget);
      await outlast(tester, SyncBannerController.syncedTime);
    });

    testWidgets('that were undone are not called synced', (tester) async {
      await pumpBanner(tester);
      cache.hold([SyncStatus.pending]);
      await outlast(tester, SyncBannerController.quietTime);
      cache.hold([]);
      await slide(tester);
      expect(height(tester), 0);
    });

    testWidgets('sent by themselves are confirmed', (tester) async {
      await pumpBanner(tester);
      cache.hold([SyncStatus.pending]);
      await outlast(tester, SyncBannerController.quietTime);
      cache.hold([]);
      sync.finish(
        request: const SyncRequest.uploads('t'),
        uploads: SyncResult(success: true, syncedCount: 1),
      );
      await slide(tester);
      expect(find.text('Synced'), findsOneWidget);
      await outlast(tester, SyncBannerController.syncedTime);
    });

    testWidgets('Sure refused stay named after a sync that worked', (tester) async {
      await pumpBanner(tester);
      cache.hold([SyncStatus.failed]);
      unawaited(controller.syncNow());
      await finishUserSync(tester);
      await outlast(tester, const Duration(minutes: 1));
      expect(find.textContaining('Sure refused 1 transaction'), findsOneWidget);
      expect(find.text('Synced'), findsNothing);
    });

    testWidgets('of an earlier run are sent at the start, and only then', (tester) async {
      await controller.sendLeftovers();
      expect(syncs, isEmpty);
      cache.hold([SyncStatus.pending]);
      unawaited(controller.sendLeftovers());
      await tester.pump();
      expect(syncs, hasLength(1));
      cache.hold([]);
      await tester.pump();
    });
  });

  group('offline', () {
    testWidgets('names what waits and how old the data is, and catches up later', (tester) async {
      sync.lastSyncTime = DateTime.now().subtract(const Duration(hours: 3));
      await pumpBanner(tester);
      sync.finish();
      cache.hold([SyncStatus.pending]);
      connection.change(isOnline: false);
      await slide(tester);
      expect(find.text('You are offline'), findsOneWidget);
      expect(find.text('1 change not sent yet'), findsOneWidget);
      expect(find.text('Last updated 3 h ago'), findsOneWidget);
      expect(syncs, isEmpty);

      connection.change(isOnline: true);
      await tester.pump();
      expect(syncs, hasLength(1));
      cache.hold([]);
      await slide(tester);
      expect(height(tester), 0);
    });

    testWidgets('coming back syncs nothing when nothing is missing', (tester) async {
      connection.change(isOnline: false);
      connection.change(isOnline: true);
      await tester.pump();
      expect(syncs, isEmpty);
    });

    for (final (missing, miss) in <(String, void Function())>[
      ('a failed sync', () => sync.finish(download: _broken)),
      ('the first download', () => DownloadedAccounts.instance.clear()),
    ]) {
      testWidgets('coming back makes up for $missing', (tester) async {
        miss();
        unawaited(controller.catchUp());
        await tester.pump();
        expect(syncs, hasLength(1));
      });
    }

    testWidgets('nothing is tried', (tester) async {
      cache.hold([SyncStatus.pending]);
      connection.change(isOnline: false);
      unawaited(controller.catchUp());
      await tester.pump();
      expect(syncs, isEmpty);
      cache.hold([]);
      await tester.pump();
    });
  });

  for (final (name, theme) in [('light', SureTheme.light), ('dark', SureTheme.dark)]) {
    testWidgets('fits a small phone in German with large text, $name', (tester) async {
      sync.lastSyncTime = DateTime.now().subtract(const Duration(days: 2));
      await pumpBanner(tester, locale: const Locale('de'), theme: theme, textScale: 2);
      cache.hold([SyncStatus.pending, SyncStatus.pending]);
      sync.finish(download: _broken);
      await slide(tester);

      expect(find.text('Synchronisierung fehlgeschlagen'), findsOneWidget);
      expect(find.text('2 Änderungen noch nicht gesendet'), findsOneWidget);
      expect(find.text('Zuletzt aktualisiert vor 2 Tagen'), findsOneWidget);
      expect(find.text('Erneut versuchen'), findsOneWidget);
      expect(tester.takeException(), isNull);
      cache.hold([]);
      await tester.pump();
    });
  }

  for (final (width, textScale, isBelow) in [(360.0, 1.0, false), (360.0, 1.3, true), (320.0, 1.0, true)]) {
    final place = isBelow ? 'below' : 'beside';
    testWidgets('the action goes $place the text at $width and text scale $textScale', (tester) async {
      await pumpBanner(tester, locale: const Locale('de'), textScale: textScale);
      tester.view.physicalSize = Size(width, 640);
      sync.finish(download: _broken);
      await slide(tester);

      final message = tester.getRect(find.text('Synchronisierung fehlgeschlagen'));
      final action = tester.getRect(find.byType(SureButton));
      expect(action.top >= message.bottom, isBelow);
      expect(action.right, width - 16);
    });
  }

  testWidgets('screen readers hear each message', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpBanner(tester);
    connection.change(isOnline: false);
    await slide(tester);
    expect(
      tester.getSemantics(find.text('You are offline')),
      matchesSemantics(label: 'You are offline', isLiveRegion: true),
    );
    semantics.dispose();
  });
}
