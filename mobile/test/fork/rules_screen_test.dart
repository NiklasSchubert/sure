import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/rule_cache.dart';
import 'package:sure_mobile/fork/rule_form_screen.dart';
import 'package:sure_mobile/fork/rule_service.dart';
import 'package:sure_mobile/fork/rules_screen.dart';

import '../support/feedback.dart';
import '../support/ink.dart';
import '../support/messages.dart';
import '../support/rule_fixtures.dart';
import '../support/rule_pages.dart';

void main() {
  late RuleServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = RuleServer([
      groupItem('g1', 'Everyday', [
        ruleJson('r1', name: 'Coffee'),
        ruleJson('r2', name: 'Tea', active: false),
      ]),
      singleItem(ruleJson('r3', name: 'Rent')),
    ]);
  });

  RulesScreen screen(http.Client client) => RulesScreen(
        service: RuleService(client: client),
        cache: RuleCache(),
        accessTokenLoader: () async => 'token',
      );

  Future<void> pumpRules(WidgetTester tester, {Locale? locale, double textScale = 1}) =>
      pumpRulePage(
        tester,
        screen(MockClient(server.answer)),
        locale: locale ?? const Locale('en'),
        textScale: textScale,
      );

  Finder rowOf(String title) => find.widgetWithText(ListTile, title);
  Finder switchOf(String title) =>
      find.descendant(of: rowOf(title), matching: find.byType(Switch));

  Future<void> choose(WidgetTester tester, Finder menu, String choice) async {
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text(choice).last);
    await tester.pumpAndSettle();
  }

  Future<void> chooseForRow(WidgetTester tester, String title, String choice) => choose(
        tester,
        find.descendant(of: rowOf(title), matching: find.byTooltip('Show menu')),
        choice,
      );

  Future<void> chooseForPage(WidgetTester tester, String choice) =>
      choose(tester, find.byTooltip('More actions'), choice);

  testWidgets('lists groups and rules with what they do and how they last ran', (tester) async {
    server.runs = [
      {
        'rule_id': 'r3', 'rule_name': 'Rent', 'status': 'failed', 'execution_type': 'manual',
        'executed_at': '2026-12-03T10:00:00Z', 'error_message': 'x', //
      },
      {
        'rule_id': 'r3', 'rule_name': 'Rent', 'status': 'success', 'execution_type': 'manual',
        'executed_at': '2026-12-02T10:00:00Z', 'transactions_modified': 5, //
      },
    ];
    await pumpRules(tester);

    expect(find.text('Everyday'), findsOneWidget);
    expect(find.text('2 rules, 1 off'), findsOneWidget);
    expect(find.text('If: Name contains "coffee"'), findsNWidgets(3));
    expect(find.text('Then: Set category: Food'), findsNWidgets(3));
    expect(find.textContaining('failed'), findsOneWidget);
    expect(find.textContaining('5 changed'), findsNothing);
    expect(tester.widget<Switch>(switchOf('Coffee')).value, isTrue);
    expect(tester.widget<Switch>(switchOf('Tea')).value, isFalse);
  });

  testWidgets('without rules it explains them', (tester) async {
    server.items = [];
    await pumpRules(tester);
    expect(find.text('No rules yet'), findsOneWidget);
  });

  testWidgets('a guest can only look', (tester) async {
    server.canEdit = false;
    await pumpRules(tester);

    expect(find.textContaining('As a guest'), findsOneWidget);
    expect(tester.widget<Switch>(switchOf('Rent')).onChanged, isNull);
    expect(tester.widget<ListTile>(rowOf('Rent')).onTap, isNull);
    expect(find.byTooltip('Show menu'), findsNothing);
    expect(find.byTooltip('Add'), findsNothing);

    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    expect(find.text('Recent runs'), findsOneWidget);
    expect(find.text('Run all rules'), findsNothing);
  });

  testWidgets('offline it shows the last list and changes nothing', (tester) async {
    await RuleCache().save(server.layout);
    await pumpRulePage(tester, screen(MockClient((_) async => throw http.ClientException('x'))));

    expect(find.text('Rent'), findsOneWidget);
    expect(find.text('Offline, showing the last loaded list'), findsOneWidget);
    expect(tester.widget<Switch>(switchOf('Rent')).onChanged, isNull);
    expect(tester.widget<ListTile>(rowOf('Rent')).onTap, isNull);
  });

  testWidgets('offline without a list it can be tried again', (tester) async {
    server.override = (_) => throw http.ClientException('x');
    await pumpRules(tester);
    expect(find.text('The rules are available once you are online'), findsOneWidget);

    server.override = null;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('Rent'), findsOneWidget);
  });

  for (final (what, answer, text) in [
    ('an older server', jsonAnswer({'status': 404, 'error': 'Not Found'}, 404), 'too old'),
    ('a crash', jsonAnswer({}, 500), 'Could not load the rules'),
  ]) {
    testWidgets('says what is wrong with $what', (tester) async {
      server.override = (_) => answer;
      await pumpRules(tester);
      expect(find.textContaining(text), findsOneWidget);
    });
  }

  testWidgets('shows a spinner until the first list arrives', (tester) async {
    final answer = Completer<http.Response>();
    await pumpRulePage(tester, screen(MockClient((_) => answer.future)), settles: false);
    await pumpAnimations(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    answer.complete(jsonAnswer({'data': server.layout}));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Rent'), findsOneWidget);
  });

  testWidgets('switches a rule off and shows what the server made of it', (tester) async {
    await pumpRules(tester);
    server.items = [singleItem(ruleJson('r3', name: 'Rent', active: false))];

    await tester.tap(switchOf('Rent'));
    await tester.pumpAndSettle();

    expect(server.writes, ['PATCH rules/r3 {"rule":{"active":false}}']);
    expect(tester.widget<Switch>(switchOf('Rent')).value, isFalse);
  });

  testWidgets('says when an email rule stayed off', (tester) async {
    await pumpRules(tester);
    server.override = (request) => request.method == 'PATCH'
        ? jsonAnswer({'data': ruleJson('r2'), 'notification_baseline_timed_out': true})
        : null;
    await tester.tap(switchOf('Tea'));
    await tester.pumpAndSettle();
    expect(find.textContaining('still off'), findsOneWidget);
  });

  testWidgets('says why a change was refused', (tester) async {
    await pumpRules(tester);
    server.override = (request) => request.method == 'PATCH'
        ? jsonAnswer({'error': 'unprocessable_entity', 'message': 'Name is odd'}, 422)
        : null;
    await tester.tap(switchOf('Rent'));
    await tester.pumpAndSettle();
    expectErrorMessage(tester, 'Name is odd');
  });

  testWidgets('deletes a rule only after a question', (tester) async {
    await pumpRules(tester);

    await chooseForRow(tester, 'Rent', 'Delete');
    expect(find.text('Delete "Rent"?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);

    await chooseForRow(tester, 'Rent', 'Delete');
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(server.writes, ['DELETE rules/r3']);
  });

  testWidgets('shows the count before a rule runs', (tester) async {
    await pumpRules(tester);

    await chooseForRow(tester, 'Rent', 'Run now');
    expect(find.text('3 transactions match.'), findsOneWidget);
    expect(find.text('1 of them is in an account you cannot see.'), findsOneWidget);
    expect(find.textContaining('set by hand'), findsOneWidget);
    expect(find.text('The active rule above it runs first.'), findsOneWidget);
    expect(find.textContaining('0.0123'), findsOneWidget);
    expect(find.text('Coffee bar'), findsOneWidget);
    expect(find.text('-€4.50'), findsOneWidget);
    expect(find.text('€2.00'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);

    await chooseForRow(tester, 'Rent', 'Run now');
    await tester.tap(find.widgetWithText(FilledButton, 'Run now'));
    await tester.pumpAndSettle();
    expect(server.writes, ['POST rules/r3/apply']);
    expectPlainMessage(tester, 'The run has started. Pull down to see the result.');
  });

  testWidgets('cannot run without knowing the count', (tester) async {
    await pumpRules(tester);
    server.override =
        (request) => request.url.path.endsWith('/confirm') ? jsonAnswer({}, 500) : null;
    await chooseForRow(tester, 'Rent', 'Run now');

    FilledButton button() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Run now'));
    expect(button().onPressed, isNull);

    server.override = null;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(button().onPressed, isNotNull);
  });

  testWidgets('runs all, resets the AI cache and deletes all, each after a question',
      (tester) async {
    await pumpRules(tester);

    await chooseForPage(tester, 'Run all rules');
    expect(find.text('7 transactions match.'), findsOneWidget);
    expect(server.writes, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Run now'));
    await tester.pumpAndSettle();

    await chooseForPage(tester, 'Reset AI cache');
    expect(server.writes, hasLength(1));
    await tester.tap(find.widgetWithText(TextButton, 'Reset'));
    await tester.pumpAndSettle();

    await chooseForPage(tester, 'Delete all rules');
    expect(find.textContaining('3 rules and all groups'), findsOneWidget);
    expect(server.writes, hasLength(2));
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(server.writes, [
      'POST rules/apply_all',
      'POST rules/clear_ai_cache',
      'DELETE rules/destroy_all',
    ]);
  });

  testWidgets('creates, renames, switches and deletes groups', (tester) async {
    await pumpRules(tester);

    await choose(tester, find.byTooltip('Add'), 'New group');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Group name'), 'Travel');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    await chooseForRow(tester, 'Everyday', 'Rename');
    await tester.enterText(find.widgetWithText(TextField, 'Group name'), 'Daily');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    await chooseForRow(tester, 'Everyday', 'Turn off all rules');
    await chooseForRow(tester, 'Everyday', 'Delete group');
    await tester.tap(find.widgetWithText(TextButton, 'Delete group'));
    await tester.pumpAndSettle();

    expect(server.writes, [
      'POST rule_groups {"rule_group":{"name":"Travel"}}',
      'PATCH rule_groups/g1 {"rule_group":{"name":"Daily"}}',
      'PATCH rule_groups/g1/activation {"active":false}',
      'DELETE rule_groups/g1',
    ]);
  });

  testWidgets('keeps the name of a group that was refused', (tester) async {
    await pumpRules(tester);
    server.override = (request) => request.method == 'POST'
        ? jsonAnswer({'error': 'unprocessable_entity', 'message': 'Name is taken'}, 422)
        : null;
    await choose(tester, find.byTooltip('Add'), 'New group');
    await tester.enterText(find.widgetWithText(TextField, 'Group name'), 'Everyday');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Name is taken'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Everyday'), findsOneWidget);
  });

  Future<void> drag(WidgetTester tester, String title, double distance) async {
    final handle = find.descendant(of: rowOf(title), matching: find.byIcon(Icons.drag_handle));
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var step = 0; step < 10; step++) {
      await gesture.moveBy(Offset(0, distance / 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('drags rules and groups into another order', (tester) async {
    await pumpRules(tester);
    await chooseForPage(tester, 'Change order');
    expect(find.byType(Switch), findsNothing);

    await drag(tester, 'Rent', -400);
    await drag(tester, 'Coffee', 90);

    expect(server.writes, [
      'PATCH rule_layout {"items":["rule:r3","group:g1"]}',
      'PATCH rule_groups/g1/reorder {"rule_ids":["r2","r1"]}',
    ]);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNWidgets(3));
  });

  testWidgets('an order that is out of date is replaced by the current one', (tester) async {
    await pumpRules(tester);
    await chooseForPage(tester, 'Change order');
    server.override = (request) => request.method == 'PATCH'
        ? jsonAnswer({'error': 'layout_changed', 'message': 'x'}, 422)
        : null;
    await drag(tester, 'Rent', -400);

    expectErrorMessage(tester, 'The rules changed meanwhile. This is their current order.');
    final rent = tester.getTopLeft(find.text('Rent')).dy;
    expect(tester.getTopLeft(find.text('Everyday')).dy, lessThan(rent));
  });

  for (final (what, failure) in [
    ('the server refuses it', () => jsonAnswer({}, 500)),
    ('there is no connection', () => throw const SocketException('Connection refused')),
  ]) {
    testWidgets('restores the order when $what and nothing loads', (tester) async {
      await pumpRules(tester);
      await chooseForPage(tester, 'Change order');
      double top(String title) => tester.getTopLeft(find.text(title)).dy;

      server.override = (_) => failure();
      await drag(tester, 'Rent', -400);
      expect(top('Everyday'), lessThan(top('Rent')));
    });
  }

  testWidgets('restores the order in a group that was not saved', (tester) async {
    await pumpRules(tester);
    await chooseForPage(tester, 'Change order');
    server.override = (_) => jsonAnswer({}, 500);
    await drag(tester, 'Coffee', 90);

    expect(server.writes, hasLength(1));
    expect(
      tester.getTopLeft(find.text('Coffee')).dy,
      lessThan(tester.getTopLeft(find.text('Tea')).dy),
    );
  });

  testWidgets('nothing can be edited until the current list is there', (tester) async {
    await RuleCache().save(server.layout);
    final answer = Completer<http.Response>();
    await pumpRulePage(
      tester,
      screen(MockClient((request) => request.url.path.endsWith('rule_layout')
          ? answer.future
          : server.answer(request))),
      settles: false,
    );
    await pumpAnimations(tester);
    expect(tester.widget<ListTile>(rowOf('Rent')).onTap, isNull);
    expect(tester.widget<Switch>(switchOf('Rent')).onChanged, isNull);

    answer.complete(jsonAnswer({'data': server.layout}));
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(rowOf('Rent')).onTap, isNotNull);
  });

  testWidgets('searches names, conditions and actions, also in closed groups', (tester) async {
    server.items = [
      groupItem('g1', 'Everyday', [
        ruleJson('r1', name: 'Coffee', conditions: [conditionJson('c', value: 'espresso')]),
        ruleJson('r2', name: 'Tea', conditions: [conditionJson('d', value: 'sencha')]),
      ]),
      singleItem(
        ruleJson('r3', name: 'Rent', conditions: [
          conditionJson('e', type: 'compound', operator: 'or', value: null, parts: [
            conditionJson('f', value: 'landlord'),
          ]),
        ], actions: [
          actionJson('a', label: 'Housing'),
        ]),
      ),
    ];
    await pumpRules(tester);
    await tester.tap(find.text('Everyday'));
    await tester.pumpAndSettle();
    expect(find.text('Coffee'), findsNothing);

    Future<void> expectFound(String query, Set<String> titles) async {
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      final shown = {
        for (final title in ['Coffee', 'Tea', 'Rent'])
          if (rowOf(title).evaluate().isNotEmpty) title,
      };
      expect(shown, titles, reason: query);
    }

    await expectFound(' ESPRESSO ', {'Coffee'});
    expect(find.text('2 rules'), findsOneWidget);
    await expectFound('landlord', {'Rent'});
    expect(find.text('Everyday'), findsNothing);
    await expectFound('housing', {'Rent'});
    await expectFound('tea', {'Tea'});
    await expectFound('bicycle', {});
    expect(find.text('No matching rules'), findsOneWidget);
    await expectFound('', {'Rent'});

    await expectFound('tea', {'Tea'});
    await chooseForPage(tester, 'Change order');
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Rent'), findsOneWidget);
  });

  testWidgets('opens the recent runs', (tester) async {
    await pumpRules(tester);
    await chooseForPage(tester, 'Recent runs');
    expect(find.text('No runs yet'), findsOneWidget);
  });

  testWidgets('a tap on a rule shows ink and opens it', (tester) async {
    await pumpRules(tester);
    final row = tester.getRect(rowOf('Rent'));
    await expectInk(tester, position: row.topLeft + const Offset(40, 20), shape: row);

    await tester.tap(find.text('Rent'));
    await tester.pumpAndSettle();
    expect(find.byType(RuleFormScreen), findsOneWidget);
  });

  testWidgets('offers to run a new rule, which is off until then', (tester) async {
    await pumpRules(tester);
    await choose(tester, find.byTooltip('Add'), 'New rule');
    await tester.tap(find.text('Add action'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exclude from budgets and reports').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Run "Saved"?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('saved but off'), findsOneWidget);
    expect(server.writes, [
      'POST rules {"rule":{"actions":[{"action_type":"exclude_transaction","value":null}]}}',
    ]);
  });

  testWidgets('fits large German text', (tester) async {
    await pumpRules(tester, locale: const Locale('de'), textScale: 2);
    expect(find.text('Regeln'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
