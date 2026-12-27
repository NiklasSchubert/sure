import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_order.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/display_settings_screen.dart';
import 'package:sure_mobile/fork/insights_feed.dart';
import 'package:sure_mobile/fork/insights_service.dart';
import 'package:sure_mobile/fork/list_page_parts.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/strings/account_settings_strings.dart';

import '../support/feedback.dart';
import '../support/messages.dart';
import 'support/account_settings_server.dart';
import 'support/transfer_fixtures.dart' show account;

void main() {
  const strings = AccountSettingsStrings(Locale('en'));
  late AccountSettingsServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
    server = AccountSettingsServer();
  });

  Future<void> pump(WidgetTester tester, {bool settles = true}) =>
      server.pump(tester, DisplaySettingsScreen(store: server.store), settles: settles);

  Object userChange(Map<String, Object?> changes) => ['PATCH', 'users/me', {'user': changes}];

  testWidgets('saves each switch on its own', (tester) async {
    await pump(tester);

    for (final (title, field, before, after) in [
      (strings.splitGrouped, 'show_split_grouped', true, false),
      (strings.balanceUpdates, 'show_balance_updates', false, true),
      (strings.ai, 'ai_enabled', true, false),
      (strings.ai, 'ai_enabled', false, true),
    ]) {
      server.requests.clear();
      expect(switchOf(tester, title).value, before);
      await flip(tester, title);
      expect(switchOf(tester, title).value, after);
      expect(server.writes, [userChange({field: after})]);
    }
  });

  testWidgets('rule suggestions are on while they are not disabled', (tester) async {
    await pump(tester);
    expect(switchOf(tester, strings.ruleSuggestions).value, isTrue);

    await flip(tester, strings.ruleSuggestions);

    expect(switchOf(tester, strings.ruleSuggestions).value, isFalse);
    expect(server.writes, [userChange({'rule_prompts_disabled': true})]);
  });

  testWidgets('chooses the language of the web app, and the one of the browser', (tester) async {
    await pump(tester);
    expect(find.textContaining('follows the language of your phone'), findsOneWidget);

    await choose(tester, strings.webLanguage, 'German (de)');
    expect(find.textContaining('German (de)'), findsOneWidget);
    await choose(tester, strings.webLanguage, strings.browserLanguage);
    await choose(tester, strings.accountOrder, 'Balance (high to low)');

    expect(server.writes, [
      userChange({'locale': 'de'}),
      userChange({'locale': null}),
      userChange({'default_account_order': 'balance_desc'}),
    ]);
  });

  testWidgets('the same choice again saves nothing', (tester) async {
    await pump(tester);

    await choose(tester, strings.accountOrder, 'Name (A-Z)');

    expect(server.writes, isEmpty);
  });

  testWidgets('switching AI tells the assistant', (tester) async {
    await pump(tester);
    expect(server.auth.user?.aiEnabled, isTrue);

    await flip(tester, strings.ai);

    expect(server.auth.user?.aiEnabled, isFalse);
  });

  testWidgets('AI cannot be switched where the server has none, nor by guests', (tester) async {
    server.user = {...server.user, 'ai_available': false, 'ai_enabled': false};
    await pump(tester);
    expect(switchOf(tester, strings.ai).onChanged, isNull);
    expect(find.text(strings.aiUnavailable), findsOneWidget);

    server = AccountSettingsServer();
    final fields = [...server.user['changeable_fields'] as List<String>]..remove('ai_enabled');
    server.user = {...server.user, 'role': 'guest', 'changeable_fields': fields};
    await tester.pumpWidget(const SizedBox());
    await pump(tester);
    expect(find.text(strings.ai), findsNothing);
    expect(find.text(strings.previewFeatures), findsOneWidget);
  });

  testWidgets('preview features load the insights and the budgets again', (tester) async {
    var insightLoads = 0;
    Session.current.keep(
      () => InsightsFeed(
        service: InsightsService(
          client: MockClient((_) async {
            insightLoads++;
            return jsonResponse({'insights': <Object>[]});
          }),
        ),
      ),
    );
    final budgets = categoryRevision.value;
    await pump(tester);

    await flip(tester, strings.splitGrouped);
    expect((insightLoads, categoryRevision.value), (0, budgets));

    await flip(tester, strings.previewFeatures);
    expect((insightLoads, categoryRevision.value), (1, budgets + 1));
  });

  testWidgets('the order of the accounts takes effect in the app too', (tester) async {
    await AccountOrder.instance.replace((isManual: true, accountIds: ['b', 'a']));
    final paths = <String>[];
    final answers = MockClient((request) async {
      paths.add(request.url.path);
      return jsonResponse({'manual': false, 'account_ids': <String, Object>{}});
    });
    await pump(tester);
    await http.runWithClient(() async {
      await flip(tester, strings.splitGrouped);
      expect(paths, isEmpty);
      await choose(tester, strings.accountOrder, 'Balance (high to low)');
    }, () => answers);
    final webSettings = find.ancestor(
      of: find.text(strings.webLanguage),
      matching: find.byType(RowSection),
    );
    expect(
      find.descendant(of: webSettings, matching: find.text(strings.accountOrder)),
      findsNothing,
    );

    expect(paths, ['/api/v1/account_order']);
    expect(AccountOrder.instance.compare(account('a'), account('b')), isNull);
  });

  testWidgets('shows what is being saved and takes nothing else meanwhile', (tester) async {
    await pump(tester);
    final answer = Completer<http.Response?>();
    server.intercept = (_) => answer.future;

    await tester.tap(find.text(strings.splitGrouped));
    await tester.pump();
    expect(spinnerIn<SwitchListTile>(strings.splitGrouped), findsOneWidget);
    expect(find.byType(BusySpinner), findsOneWidget);
    expect(switchOf(tester, strings.balanceUpdates).onChanged, isNull);

    answer.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(BusySpinner), findsNothing);
    expect(switchOf(tester, strings.balanceUpdates).onChanged, isNotNull);
  });

  testWidgets('a refused change stays undone and says why', (tester) async {
    await pump(tester);
    server.intercept = (_) => jsonResponse({'error': 'validation_failed', 'message': 'No way'}, 422);

    await flip(tester, strings.splitGrouped);

    expectErrorMessage(tester, 'No way');
    expect(switchOf(tester, strings.splitGrouped).value, isTrue);
  });

  testWidgets('a change without an answer is looked up', (tester) async {
    await pump(tester);
    server.intercept = (request) {
      if (request.method == 'GET') return null;
      server.user = {...server.user, 'show_split_grouped': false};
      return jsonResponse(null, 502);
    };

    await flip(tester, strings.splitGrouped);

    expectErrorMessage(tester, 'Could not save the setting');
    expect(switchOf(tester, strings.splitGrouped).value, isFalse);
  });

  testWidgets('a user who left still hears that it failed', (tester) async {
    await pump(tester);
    final answer = Completer<http.Response?>();
    server.intercept = (_) => answer.future;
    await tester.tap(find.text(strings.splitGrouped));
    await tester.pump();

    await leaveScreen(tester);
    answer.complete(jsonResponse({'error': 'validation_failed', 'message': 'No way'}, 422));
    await tester.pumpAndSettle();

    expectErrorMessage(tester, 'No way');
  });

  group('loading', () {
    testWidgets('spins, then shows the settings', (tester) async {
      final answer = Completer<http.Response?>();
      server.intercept = (_) => answer.future;
      await pump(tester, settles: false);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      answer.complete(null);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(strings.previewFeatures), findsOneWidget);
    });

    testWidgets('an older server cannot do it, and can be asked again', (tester) async {
      server.intercept = (request) => request.url.path.endsWith('/users/me')
          ? http.Response('{"status":404,"error":"Not Found"}', 404)
          : null;
      await pump(tester);
      expect(find.textContaining('cannot change settings from the app yet'), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);

      server.intercept = (_) => null;
      await tester.tap(find.byType(OutlinedButton));
      await tester.pumpAndSettle();
      expect(find.text(strings.previewFeatures), findsOneWidget);
    });

    testWidgets('offline without earlier settings', (tester) async {
      server.intercept = (_) => throw http.ClientException('offline');
      await pump(tester);

      expect(find.text('No connection to the server'), findsOneWidget);
    });

    testWidgets('offline with the last settings, which cannot be changed', (tester) async {
      await pump(tester);
      expect(switchOf(tester, strings.splitGrouped).onChanged, isNotNull);

      final later = AccountSettingsServer()
        ..intercept = (_) => throw http.ClientException('offline');
      server = later;
      await tester.pumpWidget(const SizedBox());
      await pump(tester);

      expect(find.textContaining('Offline, showing the last loaded settings'), findsOneWidget);
      expect(switchOf(tester, strings.splitGrouped).value, isTrue);
      expect(switchOf(tester, strings.splitGrouped).onChanged, isNull);

      later.intercept = (_) => null;
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(switchOf(tester, strings.splitGrouped).onChanged, isNotNull);
    });
  });

  for (final locale in const [Locale('en'), Locale('de')]) {
    testWidgets('fits a small phone with large text in $locale', (tester) async {
      await server.pump(
        tester,
        DisplaySettingsScreen(store: server.store),
        locale: locale,
        size: const Size(320, 6000),
        textScale: 2,
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(SwitchListTile), findsNWidgets(5));
    });
  }
}
