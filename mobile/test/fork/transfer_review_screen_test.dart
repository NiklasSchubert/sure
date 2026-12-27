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
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/fork/transfer_review_screen.dart';
import 'package:sure_mobile/fork/transfer_review_service.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/messages.dart';
import 'support/transfer_fixtures.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

Map<String, Object> _match(String id, {bool canAnswer = true}) => {
      'id': id,
      'can_answer': canAnswer,
      'outflow_transaction': transferSideJson('$id-out', cents: 10000),
      'inflow_transaction': transferSideJson('$id-in', cents: -10000, account: 'Savings'),
    };

/// Answers like the server, one match per page, and lets a test answer the writes.
class _Server {
  bool isMatchingOn = true;
  bool canSwitch = true;
  List<Map<String, Object>> matches = [_match('rent'), _match('trip')];
  final writes = <http.Request>[];
  FutureOr<http.Response> Function(http.Request request)? onWrite;
  http.Response Function()? onRead;

  late final client = MockClient((request) async {
    if (request.method != 'GET') {
      writes.add(request);
      return onWrite!(request);
    }
    final page = int.parse(request.url.queryParameters['page'] ?? '1');
    return onRead?.call() ??
        _json({
          'enabled': isMatchingOn,
          'can_switch': canSwitch,
          'transfers': matches.skip(page - 1).take(1).toList(),
          'pagination': {'page': page, 'total_pages': matches.length},
        });
  });
}

void main() {
  late _Server server;
  late RecordingTransferPublisher publisher;
  late FakeAuthProvider auth;
  late BankSyncController bankSync;
  late SurePullClock surePull;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    publisher = RecordingTransferPublisher();
    auth = FakeAuthProvider();
    bankSync = BankSyncController(
      service: BankSyncService(),
      accessToken: () async => null,
      refreshData: () async {},
      isOnline: () => false,
    );
    surePull = SurePullClock(SyncService());
  });

  tearDown(() {
    bankSync.dispose();
    surePull.dispose();
  });

  Future<void> pumpScreen(WidgetTester tester, {bool hidesAmounts = false}) async {
    tester.view.physicalSize = const Size(1080, 2800);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hidesAmounts)),
          ChangeNotifierProvider.value(value: bankSync),
          ChangeNotifierProvider.value(value: surePull),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TransferReviewScreen(
            service: TransferReviewService(client: server.client),
            publisher: publisher,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder cardOf(String id) => find.ancestor(
        of: find.textContaining('Booking $id-out'),
        matching: find.byType(CheckboxListTile),
      );
  Finder answerButton(String label) =>
      find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>());
  bool isEnabled(WidgetTester tester, String label) =>
      tester.widget<ButtonStyleButton>(answerButton(label)).enabled;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> confirmQuestion(WidgetTester tester, String action) => tap(
        tester,
        find.descendant(of: find.byType(AlertDialog), matching: find.text(action)),
      );

  void answerWithCount() => server.onWrite = (request) {
        final ids = (jsonDecode(request.body) as Map)['transfer_ids'] as List;
        server.matches = server.matches.where((match) => !ids.contains(match['id'])).toList();
        return _json({'answered_count': ids.length});
      };

  testWidgets('lists the matches of all pages with both sides', (tester) async {
    await pumpScreen(tester);

    expect(cardOf('rent'), findsOneWidget);
    expect(cardOf('trip'), findsOneWidget);
    expect(find.text('From: Checking'), findsNWidgets(2));
    expect(find.text('To: Savings'), findsNWidgets(2));
    expect(find.text('-€100.00'), findsNWidgets(2));
    expect(isEnabled(tester, 'Confirm'), isFalse);
    expect(isEnabled(tester, 'Reject'), isFalse);
  });

  testWidgets('hides amounts', (tester) async {
    await pumpScreen(tester, hidesAmounts: true);

    expect(cardOf('rent'), findsOneWidget);
    expect(find.textContaining('100'), findsNothing);
  });

  testWidgets('confirms a single match at once', (tester) async {
    answerWithCount();
    await pumpScreen(tester);

    await tap(tester, cardOf('trip'));
    await tap(tester, answerButton('Confirm (1)'));

    expect(server.writes.single.method, 'POST');
    expect(jsonDecode(server.writes.single.body), {
      'status': 'confirmed',
      'transfer_ids': ['trip'],
    });
    expect(publisher.calls, ['token: reviewed, ended ']);
    expectPlainMessage(tester, 'Confirmed 1 transfer');
    expect(cardOf('trip'), findsNothing);
    expect(cardOf('rent'), findsOneWidget);
  });

  testWidgets('rejects all after a question', (tester) async {
    answerWithCount();
    await pumpScreen(tester);

    await tap(tester, find.text('Select all'));
    await tap(tester, answerButton('Reject (2)'));
    expect(find.text('Reject 2 suggestions?'), findsOneWidget);
    await confirmQuestion(tester, 'Cancel');
    expect(server.writes, isEmpty);

    await tap(tester, answerButton('Reject (2)'));
    await confirmQuestion(tester, 'Reject');

    expect(jsonDecode(server.writes.single.body), {
      'status': 'rejected',
      'transfer_ids': ['rent', 'trip'],
    });
    expect(publisher.calls, ['token: reviewed, ended rent, trip']);
    expect(find.text('Nothing to review'), findsOneWidget);
    expect(answerButton('Reject'), findsNothing);
  });

  testWidgets('does not end matches when someone else answered one of them', (tester) async {
    server.onWrite = (_) {
      server.matches = [];
      return _json({'answered_count': 1});
    };
    await pumpScreen(tester);

    await tap(tester, find.text('Select all'));
    await tap(tester, answerButton('Reject (2)'));
    await confirmQuestion(tester, 'Reject');

    expect(publisher.calls, ['token: reviewed, ended ']);
    expectPlainMessage(tester, 'Rejected 1 transfer');
  });

  testWidgets('a match in accounts the user cannot change is only shown', (tester) async {
    server.matches = [_match('rent', canAnswer: false)];
    await pumpScreen(tester);

    expect(tester.widget<CheckboxListTile>(cardOf('rent')).onChanged, isNull);
    expect(
      find.text('You need write access to both accounts to answer this.'),
      findsOneWidget,
    );
    expect(answerButton('Confirm'), findsNothing);
  });

  testWidgets('selecting all leaves out what the user cannot answer', (tester) async {
    answerWithCount();
    server.matches = [_match('rent'), _match('trip'), _match('gift', canAnswer: false)];
    await pumpScreen(tester);

    await tap(tester, find.text('Select all'));
    await tap(tester, answerButton('Confirm (2)'));
    await confirmQuestion(tester, 'Confirm');

    expect((jsonDecode(server.writes.single.body) as Map)['transfer_ids'], ['rent', 'trip']);
    expect(cardOf('gift'), findsOneWidget);
  });

  testWidgets('an admin switches matching off, knowing what is removed', (tester) async {
    server.onWrite = (_) {
      server
        ..isMatchingOn = false
        ..matches = [];
      return _json({'enabled': false});
    };
    await pumpScreen(tester);
    final matching = find.byType(SwitchListTile);
    expect(tester.widget<SwitchListTile>(matching).value, isTrue);

    await tap(tester, matching);
    expect(find.textContaining('All open suggestions of your whole household'), findsOneWidget);
    await confirmQuestion(tester, 'Switch off');

    expect(server.writes.single.method, 'PATCH');
    expect(jsonDecode(server.writes.single.body), {'enabled': false});
    expect(tester.widget<SwitchListTile>(matching).value, isFalse);
    expect(publisher.calls, ['token: reviewed, ended rent, trip']);
  });

  testWidgets('asks before switching off even when the admin sees no suggestion', (tester) async {
    server
      ..matches = []
      ..onWrite = (_) {
        server.isMatchingOn = false;
        return _json({'enabled': false});
      };
    await pumpScreen(tester);
    final matching = find.byType(SwitchListTile);

    await tap(tester, matching);
    expect(find.textContaining('including any you cannot see here'), findsOneWidget);
    await confirmQuestion(tester, 'Cancel');
    expect(server.writes, isEmpty);
    expect(tester.widget<SwitchListTile>(matching).value, isTrue);

    await tap(tester, matching);
    await confirmQuestion(tester, 'Switch off');
    expect(jsonDecode(server.writes.single.body), {'enabled': false});
    expect(tester.widget<SwitchListTile>(matching).value, isFalse);
  });

  testWidgets('others cannot switch matching', (tester) async {
    server.canSwitch = false;
    await pumpScreen(tester);

    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged, isNull);
    expect(find.textContaining('Only admins can change this setting.'), findsOneWidget);
  });

  testWidgets('a lost answer loads everything again', (tester) async {
    server.onWrite = (_) {
      server.matches = [_match('trip')];
      throw http.ClientException('reset');
    };
    await pumpScreen(tester);

    await tap(tester, cardOf('rent'));
    await tap(tester, answerButton('Confirm (1)'));

    expectErrorMessage(tester, 'No connection to the server');
    expect(publisher.calls, ['token: unanswered']);
    expect(cardOf('rent'), findsNothing);
    expect(isEnabled(tester, 'Confirm'), isFalse);
  });

  for (final (name, answer, message) in [
    (
      'an older server',
      () => http.Response('', 404),
      "Your server can't do this yet. Update it first.",
    ),
    ('a broken server', () => http.Response('', 500), 'Could not load the suggestions'),
    (
      'no connection',
      () => throw http.ClientException('offline'),
      'No connection to the server',
    ),
  ]) {
    testWidgets('$name is told and can be tried again', (tester) async {
      server.onRead = answer;
      await pumpScreen(tester);
      expect(find.text(message), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);

      server.onRead = null;
      await tap(tester, find.text('Try Again'));
      expect(find.text(message), findsNothing);
      expect(cardOf('rent'), findsOneWidget);
    });
  }

  testWidgets('losing the connection keeps the list without its actions', (tester) async {
    await pumpScreen(tester);
    await tap(tester, cardOf('rent'));
    expect(isEnabled(tester, 'Confirm (1)'), isTrue);

    server.onRead = () => throw http.ClientException('offline');
    await tester.fling(cardOf('rent'), const Offset(0, 500), 1000);
    await tester.pumpAndSettle();

    expect(find.text('No connection to the server'), findsOneWidget);
    expect(cardOf('rent'), findsOneWidget);
    expect(isEnabled(tester, 'Confirm (1)'), isFalse);
  });

  testWidgets('asks to sign in again', (tester) async {
    auth.token = null;
    await pumpScreen(tester);

    expect(find.text('Session expired, sign in again'), findsOneWidget);
  });
}
