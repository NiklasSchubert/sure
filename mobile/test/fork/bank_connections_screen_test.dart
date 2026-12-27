import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_connections_screen.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/strings/administration_strings.dart';

import '../support/messages.dart';
import 'support/administration_server.dart';

void main() {
  const strings = AdministrationStrings(Locale('en'));
  late AdministrationServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
    server = AdministrationServer();
  });

  Map<String, dynamic> connection({
    String name = 'My bank',
    bool syncing = false,
    bool requiresUpdate = false,
    Object? lastSyncedAt = '2026-03-04T10:20:00Z',
    Object? error,
    bool? visible = true,
    Map<String, dynamic>? controls = const {
      'can_sync': true,
      'can_cancel': false,
      'can_schedule': true,
      'sync_interval_minutes': null,
      'next_sync_at': null,
    },
  }) =>
      {
        'id': 'one',
        'provider_type': 'MercuryItem',
        'name': name,
        'requires_update': requiresUpdate,
        'pending_account_setup': false,
        'sync': {
          'syncing': syncing,
          'last_synced_at': lastSyncedAt,
          'latest': {'id': 'sync-1', 'error': error},
        },
        if (visible != null) 'visible': visible,
        if (controls != null) 'controls': controls,
      };

  void serve(List<Map<String, dynamic>> connections) =>
      server.answer('GET provider_connections', {'data': connections});

  Future<void> pump(WidgetTester tester) => server.pump(
        tester,
        BankConnectionsScreen(service: server.service, openLink: server.openLink),
      );

  Future<void> perform(WidgetTester tester, String action) async {
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  testWidgets('tells the state of each connection', (tester) async {
    serve([
      connection(name: 'Fine'),
      connection(name: 'New', lastSyncedAt: null),
      connection(name: 'Expired', requiresUpdate: true),
      connection(name: 'Broken', error: {'present': true}),
    ]);
    await pump(tester);

    String stateOf(String name) {
      final tile = tester.widget<ListTile>(find.widgetWithText(ListTile, name));
      return (tile.subtitle! as Text).data!;
    }

    expect(stateOf('Fine'), startsWith('Synced '));
    expect(stateOf('New'), strings.neverSynced);
    expect(stateOf('Expired'), strings.needsAttention);
    expect(stateOf('Broken'), strings.lastSyncFailed);
  });

  testWidgets('leaves out what the web does not show', (tester) async {
    serve([connection(name: 'Shared'), connection(name: 'Private', visible: false)]);
    await pump(tester);

    expect(find.text('Shared'), findsOneWidget);
    expect(find.text('Private'), findsNothing);
  });

  testWidgets('an older server lists them for admins only', (tester) async {
    serve([connection(visible: null)]);
    for (final (household, isListed) in [
      ({'role': 'admin'}, true),
      ({'role': 'super_admin'}, true),
      ({'role': 'member'}, false),
      (const <String, dynamic>{}, false),
    ]) {
      server.answer('GET family_settings', household);
      await tester.pumpWidget(const SizedBox());
      await pump(tester);

      expect(find.text('My bank'), isListed ? findsOneWidget : findsNothing);
      expect(
        find.textContaining('cannot change settings from the app yet'),
        isListed ? findsNothing : findsOneWidget,
      );
    }
  });

  testWidgets('syncs now, watches the sync and stops watching at its end', (tester) async {
    serve([connection()]);
    server.answers['POST provider_connections/one/sync'] = (_) {
      serve([connection(syncing: true)]);
      return http.Response('', 202);
    };
    await pump(tester);

    await perform(tester, strings.syncNow);
    expect(server.writes, [
      ['POST', 'provider_connections/one/sync', {'provider_type': 'MercuryItem'}],
    ]);
    expect(find.text(strings.syncing), findsOneWidget);

    serve([connection()]);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text(strings.syncing), findsNothing);

    final requestCount = server.requests.length;
    await tester.pump(const Duration(seconds: 10));
    expect(server.requests, hasLength(requestCount));
  });

  testWidgets('cancels a running sync', (tester) async {
    serve([
      connection(syncing: true, controls: {
        'can_sync': true,
        'can_cancel': true,
        'can_schedule': false,
      }),
    ]);
    server.answers['POST syncs/sync-1/cancel'] = (_) {
      serve([connection()]);
      return http.Response('', 202);
    };
    await pump(tester);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text(strings.syncNow), findsNothing);
    expect(find.text(strings.frequency), findsNothing);
    await tester.tap(find.text(strings.cancelSync));
    await tester.pumpAndSettle();

    expect(server.writes, [
      ['POST', 'syncs/sync-1/cancel', <String, dynamic>{}],
    ]);
    expectPlainMessage(tester, strings.cancelling);
    expect(find.text(strings.syncing), findsNothing);
  });

  testWidgets('changes and clears the schedule', (tester) async {
    Map<String, dynamic> every(int? minutes) => connection(controls: {
          'can_schedule': true,
          'sync_interval_minutes': minutes,
        });
    serve([every(null)]);
    server.answer('PATCH provider_connections/one/sync_schedule', const {});
    await pump(tester);

    await perform(tester, strings.frequency);
    serve([every(60)]);
    await tester.tap(find.text(strings.every(60)));
    await tester.pumpAndSettle();
    expect(find.textContaining(strings.every(60)), findsOneWidget);

    await perform(tester, strings.frequency);
    await tester.tap(find.text(strings.usualSyncOnly));
    await tester.pumpAndSettle();

    expect([for (final write in server.writes) (write.last! as Map)['interval_minutes']], [60, null]);
  });

  testWidgets('who may do nothing, or has an older server, sees the state only', (tester) async {
    for (final controls in [
      {'can_sync': false, 'can_cancel': false, 'can_schedule': false},
      null,
    ]) {
      server.answer('GET family_settings', {'role': 'admin'});
      serve([connection(controls: controls, visible: controls == null ? null : true)]);
      await tester.pumpWidget(const SizedBox());
      await pump(tester);

      expect(find.text('My bank'), findsOneWidget);
      expect(find.byIcon(Icons.more_vert), findsNothing);
    }
  });

  testWidgets('says why a sync did not start', (tester) async {
    serve([connection()]);
    server.answer(
      'POST provider_connections/one/sync',
      {'error': 'browser_required', 'message': 'This connection can only sync from the web page'},
      409,
    );
    await pump(tester);

    await perform(tester, strings.syncNow);

    expectErrorMessage(tester, 'This connection can only sync from the web page');
  });

  testWidgets('without connections, setting one up is in the browser', (tester) async {
    serve(const []);
    await pump(tester);
    expect(find.text(strings.noConnections), findsOneWidget);

    await tester.tap(find.text(strings.manageConnections));
    await tester.pumpAndSettle();

    expect(server.openedPages.single.path, '/accounts');
  });

  testWidgets('an empty phone without a connection can try again', (tester) async {
    server.answers['GET provider_connections'] = (_) => throw http.ClientException('offline');
    await pump(tester);
    expect(find.text('No connection to the server'), findsOneWidget);

    serve([connection()]);
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('My bank'), findsOneWidget);
  });
}
