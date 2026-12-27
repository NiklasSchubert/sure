import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/rule_descriptions.dart';
import 'package:sure_mobile/fork/rule_list_rows.dart';
import 'package:sure_mobile/fork/rule_options.dart';
import 'package:sure_mobile/fork/strings/rule_strings.dart';
import 'package:sure_mobile/fork/transaction_rule.dart';

import '../support/rule_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const english = RuleStrings(Locale('en'));
  const german = RuleStrings(Locale('de'));
  final options = RuleOptions.fromJson(ruleOptionsJson);

  test('an untouched part goes by its id, a changed one in full', () {
    final saved = RuleCondition.fromJson(
      conditionJson('g', type: 'compound', operator: 'or', value: null, parts: [conditionJson('c')]),
    );
    expect(saved.toDefinition(), {'id': 'g'});

    const added = RuleCondition(type: 'transaction_name', operator: 'like', value: 'tea');
    expect(saved.withParts([...saved.parts, added]).toDefinition(), {
      'id': 'g',
      'condition_type': 'compound',
      'operator': 'or',
      'sub_conditions': [
        {'id': 'c'},
        {'condition_type': 'transaction_name', 'operator': 'like', 'value': 'tea'},
      ],
    });
  });

  test('tags are sent as a list', () {
    const action = RuleAction(type: RuleAction.tagsType, value: 'a,b');
    expect(action.toDefinition(), {
      'action_type': RuleAction.tagsType,
      'value': ['a', 'b'],
    });
  });

  test('a split is read and sent as it is', () {
    const row = {
      'type': 'percentage', 'name': 'Mine', 'share': '60', 'category_id': 'food',
      'merchant_id': null, 'tag_ids': ['t'], //
    };
    final splits = RuleSplit.parseAll(
      '{"splits":[{"type":"percentage","name":"Mine","share":"60","category_id":"food",'
      '"merchant_id":null,"tag_ids":["t"]}]}',
    );
    expect(splits?.map((split) => split.toJson()), [row]);
  });

  for (final value in [
    'no json',
    '{"splits":[{"type":"percentage","name":"A","share":"100","note":"new"}]}',
    '{"splits":[{"type":"weighted","name":"A","share":"1"}]}',
    '{"splits":[],"rounding":"up"}',
  ]) {
    test('a split the app would damage is locked: $value', () {
      final action = RuleAction.fromJson(
        actionJson('a', type: RuleAction.splitType, value: value, label: null),
      );
      expect(action.splits, isNull);
      expect(options.canEditAction(action), isFalse);
      expect(action.toDefinition(), {'id': 'a'});
    });
  }

  test('only parts the app has an input for can be edited', () {
    bool canEdit(String type, String operator) =>
        options.canEditCondition(RuleCondition(type: type, operator: operator));

    expect(canEdit('transaction_name', 'like'), isTrue);
    expect(canEdit('transaction_name', 'sounds_like'), isFalse);
    expect(canEdit('moon_phase', '='), isFalse);
    expect(canEdit('compound', 'or'), isFalse);
    expect(options.canEditGroup(const RuleCondition(type: 'compound', operator: 'xor')), isFalse);
    expect(options.canEditAction(const RuleAction(type: 'exclude_transaction')), isTrue);
    expect(options.canEditAction(const RuleAction(type: 'explode')), isFalse);
  });

  test('puts conditions and actions into words', () {
    final group = RuleCondition.fromJson(
      conditionJson('g', type: 'compound', operator: 'or', value: null, parts: [
        conditionJson('1'),
        conditionJson('2', type: 'transaction_type', operator: '=', value: 'expense'),
        conditionJson('3', type: 'transaction_notes', operator: 'is_null', value: null),
      ]),
    );
    expect(
      german.describeCondition(group),
      'Mindestens eine davon: Name enthält „coffee“, Art ist Ausgabe, Notizen ist leer',
    );

    const amount = RuleCondition(type: 'transaction_amount', operator: '>', value: '1200.5');
    expect(english.describeCondition(amount), 'Amount is greater than 1,200.5');
    expect(english.describeCondition(amount, hideAmounts: true), isNot(contains('1,200')));

    const hidden = RuleCondition(type: 'transaction_account', operator: '=', value: 'x');
    expect(english.describeCondition(hidden), 'Account is something you cannot see');

    const unknown = RuleCondition(type: 'moon_phase', operator: 'near', value: 'full');
    expect(english.describeCondition(unknown), 'moon_phase near "full"');

    expect(english.describeAction(RuleAction.fromJson(actionJson('a'))), 'Set category: Food');
  });

  test('a drag counts the moved entry', () {
    expect(movedInList(['a', 'b', 'c'], 0, 2), ['b', 'a', 'c']);
    expect(movedInList(['a', 'b', 'c'], 0, 3), ['b', 'c', 'a']);
    expect(movedInList(['a', 'b', 'c'], 2, 0), ['c', 'a', 'b']);
  });
}
