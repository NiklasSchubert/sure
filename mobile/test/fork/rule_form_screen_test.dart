import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';
import 'package:sure_mobile/fork/rule_form_screen.dart';
import 'package:sure_mobile/fork/rule_service.dart';
import 'package:sure_mobile/fork/transaction_rule.dart';

import '../support/messages.dart';
import '../support/rule_fixtures.dart';
import '../support/rule_pages.dart';
import '../support/taps.dart';
import '../support/unsaved_edits.dart';

void main() {
  late RuleServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = RuleServer([]);
  });

  Future<void> pumpForm(
    WidgetTester tester, {
    Map<String, dynamic>? rule,
    Locale locale = const Locale('en'),
    double textScale = 1,
    bool hideAmounts = false,
  }) async {
    await pumpRulePage(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<SavedRule>(
              builder: (_) => RuleFormScreen(
                rule: rule == null ? null : TransactionRule.fromJson(rule),
                service: RuleService(client: MockClient(server.answer)),
                accessTokenLoader: () async => 'token',
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
      locale: locale,
      textScale: textScale,
      hideAmounts: hideAmounts,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tapControl(tester, find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> select(WidgetTester tester, String label, String choice) async {
    await tester.tap(find.widgetWithText(RecurringSelect<String>, label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(choice).last);
    await tester.pumpAndSettle();
  }

  Map<String, dynamic> sentRule() {
    final write = server.writes.single;
    return (jsonDecode(write.substring(write.indexOf('{'))) as Map)['rule'] as Map<String, dynamic>;
  }

  testWidgets('creates a rule from its parts', (tester) async {
    await pumpForm(tester);

    await tapText(tester, 'Add condition');
    await tester.enterText(find.widgetWithText(TextField, 'Value'), ' coffee ');
    await tapText(tester, 'Done');
    expect(find.text('Name contains "coffee"'), findsOneWidget);

    await tapText(tester, 'Add group of conditions');
    await select(tester, 'What to look at', 'Amount');
    await tester.enterText(find.widgetWithText(TextField, 'Value'), '4.50');
    await tapText(tester, 'Done');
    await tapText(tester, 'Add action');
    await tapText(tester, 'Choose category');
    await tapText(tester, 'Fun');
    await tapText(tester, 'Done');
    expect(find.text('Set category: Fun'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(TextField, 'Rule name (optional)'));
    await tester.enterText(find.widgetWithText(TextField, 'Rule name (optional)'), 'Coffee');
    await tapText(tester, 'Apply no further rules afterwards');
    await tapText(tester, 'Save');

    expect(server.writes.single, startsWith('POST rules '));
    expect(sentRule(), {
      'name': 'Coffee',
      'stop_processing': true,
      'conditions': [
        {'condition_type': 'transaction_name', 'operator': 'like', 'value': 'coffee'},
        {
          'condition_type': 'compound',
          'operator': 'or',
          'sub_conditions': [
            {'condition_type': 'transaction_amount', 'operator': '>', 'value': '4.5'},
          ],
        },
      ],
      'actions': [
        {'action_type': 'set_transaction_category', 'value': 'fun'},
      ],
    });
    expect(find.byType(RuleFormScreen), findsNothing);
  });

  group('with parts of a newer server', () {
    final rule = ruleJson(
      'r1',
      name: 'Odd',
      conditions: [
        conditionJson('c1'),
        conditionJson('c2', type: 'moon_phase', operator: '=', value: 'full'),
        conditionJson('c3', type: 'compound', operator: 'or', value: null, parts: [
          conditionJson('c4', type: 'compound', operator: 'and', value: null),
        ]),
      ],
      actions: [actionJson('a1'), actionJson('a2', type: 'explode', value: null, label: null)],
    );

    testWidgets('they are shown but locked', (tester) async {
      await pumpForm(tester, rule: rule);
      final locked = find.text('Cannot be changed in this version of the app. It stays as it is.');
      expect(locked, findsNWidgets(3));
      expect(find.text('Moon phase'), findsNothing);
      expect(find.byTooltip('Remove "explode"'), findsNothing);
    });

    testWidgets('they stay when the rest changes', (tester) async {
      await pumpForm(tester, rule: rule);
      await tapText(tester, 'Name contains "coffee"');
      await tester.enterText(find.widgetWithText(TextField, 'Value'), 'tea');
      await tapText(tester, 'Done');
      await tapText(tester, 'Set category: Food');
      await tapText(tester, 'Food');
      await tapText(tester, 'Fun');
      await tapText(tester, 'Done');
      await tapText(tester, 'Save');

      expect(server.writes.single, startsWith('PATCH rules/r1 '));
      expect(sentRule(), {
        'conditions': [
          {'id': 'c1', 'condition_type': 'transaction_name', 'operator': 'like', 'value': 'tea'},
          {'id': 'c2'},
          {'id': 'c3'},
        ],
        'actions': [
          {'id': 'a1', 'action_type': 'set_transaction_category', 'value': 'fun'},
          {'id': 'a2'},
        ],
        'definition_version': 'v1',
      });
    });
  });

  testWidgets('an AI action without a provider can only be removed', (tester) async {
    await pumpForm(
      tester,
      rule: ruleJson('r1', actions: [
        actionJson('a1'),
        actionJson('a2', type: 'auto_categorize', value: null, label: null),
      ]),
    );
    expect(find.text('Not available at the moment'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Remove "Categorize with AI"'));
    await tester.tap(find.byTooltip('Remove "Categorize with AI"'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Save');
    expect(sentRule(), {
      'actions': [
        {'id': 'a1'},
      ],
      'definition_version': 'v1',
    });
  });

  testWidgets('picks an account from a list and needs a choice', (tester) async {
    await pumpForm(tester);
    await tapText(tester, 'Add condition');
    await tapText(tester, 'Done');
    expect(find.text('Enter a value'), findsOneWidget);

    await select(tester, 'What to look at', 'Account');
    await tapText(tester, 'Done');
    expect(find.text('Choose something'), findsOneWidget);
    await tapText(tester, 'Choose');
    await tapText(tester, 'Cash');
    await tapText(tester, 'Done');
    expect(find.text('Account is Cash'), findsOneWidget);
  });

  testWidgets('splits have to add up', (tester) async {
    await pumpForm(tester);
    await tapText(tester, 'Add action');
    await select(tester, 'Action', 'Split');
    await tapText(tester, 'Done');
    expect(find.text('Add at least 2 splits'), findsOneWidget);

    Future<void> addSplit(String name, String share) async {
      await tapText(tester, 'Add split');
      await tester.enterText(find.widgetWithText(TextField, 'Name of the split'), name);
      await tester.enterText(find.widgetWithText(TextField, 'Percent').last, share);
      await tapText(tester, 'Done');
    }

    await addSplit('Mine', '60');
    await addSplit('Yours', '30');
    await tapText(tester, 'Done');
    expect(find.text('The percentages have to add up to 100'), findsOneWidget);

    await tapText(tester, 'Yours: 30 %');
    await tester.enterText(find.widgetWithText(TextField, 'Percent').last, '40');
    await tapText(tester, 'Done');
    await tapText(tester, 'Done');
    await tapText(tester, 'Save');

    final rows = ((sentRule()['actions'] as List).single as Map)['split_rows'] as List;
    expect(rows.map((row) => (row as Map)['share']), ['60', '40']);
  });

  testWidgets('shows the matches of what is not saved yet', (tester) async {
    await pumpForm(tester, rule: ruleJson('r1'));
    await tapText(tester, 'Show matching transactions');

    expect(find.text('3 transactions match.'), findsOneWidget);
    expect(find.text('Coffee bar'), findsOneWidget);
    expect(find.text('Run now'), findsNothing);
    expect(server.previews.single, {
      'rule': {
        'conditions': [
          {'id': 'r1-c'},
        ],
        'effective_date': null,
      },
    });
    expect(server.writes, isEmpty);
  });

  testWidgets('puts the rule into a new group', (tester) async {
    await pumpForm(tester, rule: ruleJson('r1'));
    await tapText(tester, 'No group');
    await tester.tap(find.text('New group').last);
    await tester.pumpAndSettle();
    await tapText(tester, 'Save');
    expectErrorInSaveBar(tester, 'New group: Enter a name');

    await tester.enterText(find.widgetWithText(TextField, 'Group name'), 'Travel');
    await tapText(tester, 'Save');
    expect(sentRule(), {'new_rule_group_name': 'Travel'});
  });

  testWidgets('needs an action, and shows what the server refuses', (tester) async {
    await pumpForm(tester);
    await tapText(tester, 'Save');
    expectErrorInSaveBar(tester, 'Add what the rule should do');

    await tapText(tester, 'Add action');
    await select(tester, 'Action', 'Exclude from budgets and reports');
    await tapText(tester, 'Done');
    server.override = (_) => jsonAnswer({'error': 'x', 'message': 'Not like this'}, 422);
    await tapText(tester, 'Save');
    expectErrorInSaveBar(tester, 'Not like this');
  });

  group('when the rule was changed elsewhere', () {
    Future<void> saveOutdated(WidgetTester tester) async {
      await pumpForm(tester, rule: ruleJson('r1', name: 'Coffee'));
      await tapText(tester, 'Name contains "coffee"');
      await tester.enterText(find.widgetWithText(TextField, 'Value'), 'tea');
      await tapText(tester, 'Done');
      server.override = (request) => switch (request.method) {
            'PATCH' => jsonAnswer({'error': 'rule_changed', 'message': 'x'}, 409),
            'GET' when request.url.path.endsWith('/rules/r1') => jsonAnswer({
                'data': ruleJson(
                  'r1',
                  name: 'Coffee at work',
                  conditions: [conditionJson('c1', value: 'espresso')],
                  version: 'v2',
                ),
              }),
            _ => null,
          };
      await tapText(tester, 'Save');
    }

    testWidgets('what was entered stays until the user gives it up', (tester) async {
      await saveOutdated(tester);
      expect(find.text('Load current rule'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Name contains "tea"'), findsOneWidget);
      expectErrorInSaveBar(tester, 'The rule was changed meanwhile');
    });

    testWidgets('the current rule can be loaded and edited', (tester) async {
      await saveOutdated(tester);
      await tester.tap(find.text('Load current rule'));
      await tester.pumpAndSettle();
      expect(find.text('Name contains "espresso"'), findsOneWidget);
      expect(find.text('Name contains "tea"'), findsNothing);
      expect(find.widgetWithText(TextField, 'Coffee at work'), findsOneWidget);

      server.override = null;
      server.writes.clear();
      await tester.ensureVisible(find.byTooltip('Remove "Name contains "espresso""'));
      await tester.tap(find.byTooltip('Remove "Name contains "espresso""'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Save');
      expect(sentRule(), {'conditions': <Object>[], 'definition_version': 'v2'});
    });

    testWidgets('a failed load keeps what was entered', (tester) async {
      await saveOutdated(tester);
      server.override = (_) => throw http.ClientException('x');
      await tester.tap(find.text('Load current rule'));
      await tester.pumpAndSettle();
      expect(find.text('Name contains "tea"'), findsOneWidget);
      expectErrorInSaveBar(tester, 'No connection to the server');
    });
  });

  testWidgets('hides amounts, but not in the field that edits one', (tester) async {
    const split = '{"splits":[{"type":"fixed","name":"Mine","share":"17.5"},'
        '{"type":"percentage","name":"Yours","share":"100"}]}';
    await pumpForm(
      tester,
      rule: ruleJson(
        'r1',
        conditions: [
          conditionJson('c1', type: 'transaction_amount', operator: '>', value: '23.5'),
          conditionJson('c2', type: 'compound', operator: 'or', value: null, parts: [
            conditionJson('c3', type: 'transaction_amount', operator: '>', value: '23.5'),
          ]),
        ],
        actions: [actionJson('a1', type: RuleAction.splitType, value: split, label: null)],
      ),
      hideAmounts: true,
    );
    expect(find.textContaining('23.5'), findsNothing);
    final amount = find.text('Amount is greater than ••••');
    expect(amount, findsNWidgets(2));

    await tester.tap(amount.first);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '23.5'), findsOneWidget);
    await tapText(tester, 'Done');

    await tapText(tester, 'Split: 2 splits');
    expect(find.text('Mine: ••••'), findsOneWidget);
    expect(find.text('Yours: 100 %'), findsOneWidget);
  });

  testWidgets('asks before edits are lost', (tester) async {
    await pumpForm(tester, rule: ruleJson('r1', name: 'Coffee'));
    await expectNoQuestionBeforeLeaving(tester, find.byType(RuleFormScreen));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(TextField, 'Coffee'));
    await tester.enterText(find.widgetWithText(TextField, 'Coffee'), 'Tea');
    await tester.pumpAndSettle();
    await expectQuestionBeforeLeaving(tester, find.byType(RuleFormScreen));
  });

  testWidgets('offline the form can be tried again', (tester) async {
    server.override = (_) => throw http.ClientException('x');
    await pumpForm(tester);
    expect(find.text('No connection to the server'), findsOneWidget);

    server.override = null;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('Add condition'), findsOneWidget);
  });

  testWidgets('fits large German text', (tester) async {
    await pumpForm(
      tester,
      rule: ruleJson('r1', conditions: [
        conditionJson('g', type: 'compound', operator: 'or', value: null, parts: [conditionJson('c')]),
      ]),
      locale: const Locale('de'),
      textScale: 2,
    );
    expect(find.text('Name enthält „coffee“'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
