import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/insights_dashboard_card.dart';
import 'package:sure_mobile/fork/insights_feed.dart';
import 'package:sure_mobile/fork/insights_screen.dart';
import 'package:sure_mobile/fork/insights_service.dart';
import 'package:sure_mobile/fork/recurring_screen.dart';
import 'package:sure_mobile/fork/strings/insight_strings.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/feedback.dart';
import '../support/insight_fixtures.dart';
import '../support/refused_connection.dart';

/// Keeps insights like the server does, and records what was asked of it.
class _Server {
  List<Map<String, dynamic>> listed;
  Map<String, Map<String, dynamic>> acknowledged = {};
  final List<String> writes = [];

  /// Answers instead of the server, which has carried out the request by then
  /// unless [isRefusing].
  FutureOr<http.Response> Function(http.Request request)? override;
  bool isRefusing = false;

  _Server(this.listed);

  Future<http.Response> answer(http.Request request) async {
    final action = request.url.pathSegments.last;
    if (request.method != 'GET') writes.add(action);
    if (!isRefusing) _carryOut(action, request.url.pathSegments);

    final replacement = override;
    if (replacement != null) return replacement(request);
    if (request.method == 'GET') return json({'insights': listed});
    return action == 'refresh' ? json({'message': 'queued'}, 202) : http.Response('', 204);
  }

  void _carryOut(String action, List<String> path) {
    if (action == 'acknowledge') {
      final id = path[path.length - 2];
      acknowledged = {...acknowledged, id: listed.firstWhere((insight) => insight['id'] == id)};
      listed = listed.where((insight) => insight['id'] != id).toList();
    }
    if (action == 'unacknowledge') {
      final insight = acknowledged[path[path.length - 2]];
      if (insight != null) listed = [insight, ...listed];
    }
  }
}

http.Response json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  late Object refused;
  setUpAll(() async => refused = await refusedConnection());

  const strings = InsightStrings(Locale('en'));

  setUp(() => SharedPreferences.setMockInitialValues({}));

  InsightsFeed feedOf(_Server server) =>
      InsightsFeed(service: InsightsService(client: MockClient(server.answer)));

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    bool hideAmounts = false,
    String userId = 'user-1',
    bool settles = true,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final bankSync = BankSyncController(
      service: BankSyncService(),
      accessToken: () async => null,
      refreshData: () async {},
      isOnline: () => false,
    );
    final surePull = SurePullClock(SyncService());
    addTearDown(bankSync.dispose);
    addTearDown(surePull.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => SignedInAuthProvider(userId: userId)),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hideAmounts)),
          ChangeNotifierProvider.value(value: bankSync),
          ChangeNotifierProvider.value(value: surePull),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
    if (settles) await tester.pumpAndSettle();
  }

  Future<void> pumpScreen(WidgetTester tester, _Server server, {bool hideAmounts = false}) =>
      pump(tester, InsightsScreen(feed: feedOf(server)), hideAmounts: hideAmounts);

  Future<void> acknowledgeFirst(WidgetTester tester) async {
    await tester.tap(find.text(strings.acknowledge).first);
    await tester.pumpAndSettle();
  }

  testWidgets('lists the insights in the order of the server', (tester) async {
    await pumpScreen(tester, _Server([insightJson('b', type: 'bank_fees'), insightJson('a')]));

    expect(find.text('Fees · Jun 14, 2026'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Insight b')).dy,
      lessThan(tester.getTopLeft(find.text('Insight a')).dy),
    );
    expect(find.text('Your net worth crossed €10,000.00.'), findsNWidgets(2));
  });

  testWidgets('hides the numbers in the texts', (tester) async {
    final server = _Server([insightJson('a', title: 'Milestone: €10,000.00')]);
    await pumpScreen(tester, server, hideAmounts: true);

    expect(find.text('Milestone: ••••'), findsOneWidget);
    expect(find.text('Your net worth crossed ••••.'), findsOneWidget);
    expect(find.textContaining('10,000'), findsNothing);
  });

  testWidgets('says when there are none and never generates by itself', (tester) async {
    final server = _Server([]);
    await pumpScreen(tester, server);

    expect(find.text(strings.noInsights), findsOneWidget);
    expect(server.writes, isEmpty);
  });

  testWidgets('acknowledges an insight and undoes it', (tester) async {
    final server = _Server([insightJson('a'), insightJson('b')]);
    await pumpScreen(tester, server);

    await acknowledgeFirst(tester);
    expect(find.text('Insight a'), findsNothing);
    expect(find.text('Insight b'), findsOneWidget);
    expect(find.text(strings.acknowledged), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Insight a'), findsOneWidget);
    expect(find.text(strings.restored), findsOneWidget);
    expect(server.writes, ['acknowledge', 'unacknowledge']);
  });

  testWidgets('a double tap acknowledges once', (tester) async {
    final server = _Server([insightJson('a')]);
    await pumpScreen(tester, server);

    await tester.tap(find.text(strings.acknowledge));
    await tester.tap(find.text(strings.acknowledge), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(server.writes, ['acknowledge']);
  });

  testWidgets('the tapped button shows that an acknowledgement runs', (tester) async {
    final answer = Completer<http.Response>();
    final server = _Server([insightJson('a'), insightJson('b')]);
    await pumpScreen(tester, server);
    server.override = (_) => answer.future;

    await tester.tap(find.text(strings.acknowledge).first);
    await tester.pump();
    expect(find.byType(BusySpinner), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    server.override = null;
    answer.complete(http.Response('', 204));
    await tester.pumpAndSettle();
    expect(find.byType(BusySpinner), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text(strings.acknowledged), findsOneWidget);
  });

  testWidgets('says when an acknowledgement failed after the user left', (tester) async {
    final answer = Completer<http.Response>();
    final server = _Server([insightJson('a')])..isRefusing = true;
    await pumpScreen(tester, server);
    server.override = (_) => answer.future;
    await tester.tap(find.text(strings.acknowledge));
    await tester.pump();

    await leaveScreen(tester);
    answer.complete(json({'error': 'forbidden'}, 403));
    await tester.pumpAndSettle();
    expect(find.text(strings.notForGuests), findsOneWidget);
  });

  testWidgets('a lost answer to an acknowledgement still offers the undo', (tester) async {
    final server = _Server([insightJson('a')]);
    await pumpScreen(tester, server);
    server.override = (request) {
      server.override = null;
      throw http.ClientException('lost');
    };

    await acknowledgeFirst(tester);

    expect(find.text(strings.acknowledged), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(find.text('Insight a'), findsNothing);
  });

  testWidgets('offline keeps the list and stops changes', (tester) async {
    final server = _Server([insightJson('a')]);
    await pumpScreen(tester, server);
    server
      ..isRefusing = true
      ..override = (_) => throw http.ClientException('offline');

    await acknowledgeFirst(tester);

    expect(find.text(strings.outcomeUnknown), findsOneWidget);
    expect(find.text(strings.offline), findsOneWidget);
    expect(find.text('Insight a'), findsOneWidget);
    await acknowledgeFirst(tester);
    await tester.tap(find.text(strings.checkForNew));
    expect(server.writes, ['acknowledge']);
  });

  testWidgets('while the server is off, changes can be tried again', (tester) async {
    final server = _Server([insightJson('a')]);
    await pumpScreen(tester, server);
    server
      ..isRefusing = true
      ..override = (_) => throw refused;
    await acknowledgeFirst(tester);
    expect(find.text(strings.neverSent), findsOneWidget);
    expect(find.text(strings.offline), findsNothing);

    server
      ..isRefusing = false
      ..override = null;
    await acknowledgeFirst(tester);
    expect(find.text(strings.acknowledged), findsOneWidget);

    server
      ..isRefusing = true
      ..override = (_) => throw refused;
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text(strings.neverSent), findsOneWidget);
    server
      ..isRefusing = false
      ..override = null;
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Insight a'), findsOneWidget);
  });

  testWidgets('a failed undo stays on offer', (tester) async {
    final server = _Server([insightJson('a')]);
    await pumpScreen(tester, server);
    await acknowledgeFirst(tester);
    server
      ..isRefusing = true
      ..override = (_) => throw http.ClientException('offline');

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text(strings.outcomeUnknown), findsOneWidget);

    server
      ..isRefusing = false
      ..override = null;
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Insight a'), findsOneWidget);
  });

  testWidgets('says when an undone insight no longer applies', (tester) async {
    final server = _Server([insightJson('a')]);
    await pumpScreen(tester, server);
    await acknowledgeFirst(tester);
    server.acknowledged = {};

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(find.text(strings.noLongerApplies), findsOneWidget);
  });

  testWidgets('a server without the undo says so', (tester) async {
    final server = _Server([insightJson('a')]);
    await pumpScreen(tester, server);
    await acknowledgeFirst(tester);
    server.override = (_) => json({'status': 404, 'error': 'Not Found'}, 404);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(find.text(strings.actionUnsupported), findsOneWidget);
    expect(find.text(strings.unsupportedByServer), findsNothing);
  });

  testWidgets('tells a guest why nothing changed', (tester) async {
    final server = _Server([insightJson('a')])..isRefusing = true;
    await pumpScreen(tester, server);
    server.override = (_) => json({'error': 'forbidden', 'message': 'Guests cannot'}, 403);

    await acknowledgeFirst(tester);

    expect(find.text(strings.notForGuests), findsOneWidget);
    expect(find.text('Insight a'), findsOneWidget);
  });

  testWidgets('leaving during an acknowledgement still updates the shared list', (tester) async {
    final server = _Server([insightJson('a')]);
    final answer = Completer<http.Response>();
    final feed = InsightsFeed(
      service: InsightsService(
        client: MockClient(
          (request) => request.method == 'GET' ? server.answer(request) : answer.future,
        ),
      ),
    );
    await pump(tester, InsightsScreen(feed: feed));
    await tester.tap(find.text(strings.acknowledge));
    await tester.pump();

    await pump(tester, const SizedBox());
    answer.complete(http.Response('', 204));
    await tester.pumpAndSettle();

    expect(feed.insights, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving before the token arrives still sends the change', (tester) async {
    final server = _Server([insightJson('a')]);
    final feed = feedOf(server);
    var token = Completer<String?>()..complete('token');
    await pump(tester, InsightsScreen(feed: feed, accessTokenLoader: () => token.future));

    Future<void> leaveBeforeToken(Finder button) async {
      token = Completer<String?>();
      await tester.tap(button);
      await tester.pump();
      await pump(tester, const SizedBox());
      token.complete('token');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await leaveBeforeToken(find.text(strings.acknowledge));
    expect(server.writes, ['acknowledge']);
    expect(feed.insights, isEmpty);

    server.listed = [insightJson('b')];
    await pump(tester, InsightsScreen(feed: feed, accessTokenLoader: () => token.future));
    await acknowledgeFirst(tester);
    await leaveBeforeToken(find.text('Undo'));
    expect(server.writes, ['acknowledge', 'acknowledge', 'unacknowledge']);
    expect(feed.insights!.single.id, 'b');
  });

  testWidgets('never shows the list of the previous user', (tester) async {
    final server = _Server([insightJson('a')]);
    final feed = feedOf(server);
    await feed.open('user-1');
    await feed.load('token');

    for (final widget in [
      Scaffold(body: InsightsDashboardCard(feed: feed)),
      InsightsScreen(feed: feed),
    ]) {
      await feed.open('user-1');
      await feed.load('token');
      await pump(tester, widget, settles: false);
      expect(find.text('Insight a'), findsOneWidget);
      await tester.pumpAndSettle();

      // Without the providers, or they would keep the first user
      await tester.pumpWidget(const SizedBox());
      await pump(tester, widget, userId: 'user-2', settles: false);
      expect(find.text('Insight a'), findsNothing);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('checking for new insights', () {
    testWidgets('notices that the last insight expired', (tester) async {
      final server = _Server([insightJson('a')]);
      await pumpScreen(tester, server);

      await tester.tap(find.text(strings.checkForNew));
      await tester.pump();
      server.listed = [];
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();

      expect(find.text(strings.noInsights), findsOneWidget);
      expect(find.text(strings.updated), findsOneWidget);
    });

    testWidgets('does not take an acknowledgement for a finding', (tester) async {
      await pumpScreen(tester, _Server([insightJson('a'), insightJson('b')]));

      await tester.tap(find.text(strings.checkForNew));
      await tester.pump();
      await tester.tap(find.text(strings.acknowledge).first);
      for (final seconds in [5, 10, 15, 30]) {
        await tester.pump(Duration(seconds: seconds));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text(strings.nothingNewYet), findsOneWidget);
    });

    testWidgets('leaves an undo on offer when it ends', (tester) async {
      final server = _Server([insightJson('a'), insightJson('b')]);
      await pumpScreen(tester, server);
      await tester.tap(find.text(strings.checkForNew));
      await tester.pump();
      server.listed = [insightJson('b', generatedAt: '2026-06-15T05:45:00Z'), insightJson('a')];
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 8));

      await tester.tap(find.text(strings.acknowledge).last);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text(strings.checkForNew), findsOneWidget);
      // A message that was sent away needs a moment to leave the screen
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Undo'), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text(strings.updated), findsOneWidget);
    });

    testWidgets('waits until the list has changed', (tester) async {
      final server = _Server([insightJson('a')]);
      await pumpScreen(tester, server);

      await tester.tap(find.text(strings.checkForNew));
      await tester.pump();
      await tester.tap(find.text(strings.checking));
      await tester.pump();
      expect(server.writes, ['refresh']);
      expect(find.text(strings.checkQueued), findsOneWidget);
      expect(find.text(strings.checking), findsOneWidget);

      server.listed = [insightJson('new'), insightJson('a')];
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(find.text('Insight new'), findsOneWidget);
      expect(find.text(strings.checking), findsOneWidget);

      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text(strings.checkForNew), findsOneWidget);
      expect(find.text(strings.updated), findsOneWidget);
      expect(server.writes, ['refresh']);
    });

    testWidgets('gives up when nothing changes', (tester) async {
      await pumpScreen(tester, _Server([]));

      await tester.tap(find.text(strings.checkForNew));
      for (final seconds in [5, 10, 15, 30]) {
        await tester.pump();
        expect(find.text(strings.checking), findsOneWidget);
        await tester.pump(Duration(seconds: seconds));
      }
      await tester.pumpAndSettle();

      expect(find.text(strings.checkForNew), findsOneWidget);
      expect(find.text(strings.nothingNewYet), findsOneWidget);
    });

    testWidgets('does not repeat a request whose answer got lost', (tester) async {
      final server = _Server([]);
      await pumpScreen(tester, server);
      server.override = (_) => json({}, 504);

      await tester.tap(find.text(strings.checkForNew));
      await tester.pumpAndSettle();

      expect(find.text(strings.checkOutcomeUnknown), findsOneWidget);
      expect(server.writes, ['refresh']);
    });

    testWidgets('stops when the screen closes', (tester) async {
      await pumpScreen(tester, _Server([]));
      await tester.tap(find.text(strings.checkForNew));
      await tester.pump();

      await pump(tester, const SizedBox());

      expect(tester.takeException(), isNull);
    });
  });

  for (final (reason, answer, text) in [
    ('preview features are off', json({'error': 'feature_disabled'}, 403), strings.previewFeaturesOff),
    ('the server is too old', json({'status': 404, 'error': 'Not Found'}, 404), strings.unsupportedByServer),
    ('the server fails', json({}, 500), strings.loadFailed),
  ]) {
    testWidgets('explains when $reason and tries again', (tester) async {
      final server = _Server([insightJson('a')])..override = (_) => answer;
      await pumpScreen(tester, server);
      expect(find.text(text), findsWidgets);

      server.override = null;
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text('Insight a'), findsOneWidget);
    });
  }

  testWidgets('a link opens its screen', (tester) async {
    await pumpScreen(tester, _Server([insightJson('a', type: 'subscription_audit')]));

    await tester.tap(find.text(strings.reviewRecurring));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(RecurringScreen), findsOneWidget);
  });

  group('on the dashboard', () {
    Future<void> pumpCard(WidgetTester tester, _Server server, {bool hideAmounts = false}) => pump(
          tester,
          Scaffold(body: InsightsDashboardCard(feed: feedOf(server))),
          hideAmounts: hideAmounts,
        );

    testWidgets('shows the first three and follows changes on the screen', (tester) async {
      final server = _Server([for (final id in ['a', 'b', 'c', 'd']) insightJson(id)]);
      await pumpCard(tester, server);
      expect(find.text('Insight c'), findsOneWidget);
      expect(find.text('Insight d'), findsNothing);

      await tester.tap(find.text(strings.title));
      await tester.pumpAndSettle();
      await acknowledgeFirst(tester);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.text('Insight a'), findsNothing);
      expect(find.text('Insight d'), findsOneWidget);
    });

    testWidgets('hides numbers', (tester) async {
      final server = _Server([insightJson('a', title: 'Milestone: €10,000.00')]);
      await pumpCard(tester, server, hideAmounts: true);

      expect(find.text('Milestone: ••••'), findsOneWidget);
    });

    testWidgets('takes no room without insights or access to them', (tester) async {
      final server = _Server([]);
      await pumpCard(tester, server);
      expect(tester.getSize(find.byType(InsightsDashboardCard)).height, 0);

      server.override = (_) => json({'error': 'feature_disabled'}, 403);
      await pumpCard(tester, server);
      expect(tester.getSize(find.byType(InsightsDashboardCard)).height, 0);
    });
  });
}
