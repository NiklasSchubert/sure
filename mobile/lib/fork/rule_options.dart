import 'transaction_rule.dart';

class RuleChoice {
  final String value;
  final String label;

  const RuleChoice(this.value, this.label);
}

class RuleOperator {
  final String value;
  final String label;
  final bool needsValue;

  const RuleOperator({required this.value, required this.label, required this.needsValue});
}

enum RuleConditionInput { text, number, select }

class RuleConditionOption {
  final String type;
  final String label;
  final RuleConditionInput input;
  final List<RuleOperator> operators;
  final List<RuleChoice> choices;

  const RuleConditionOption({
    required this.type,
    required this.label,
    required this.input,
    required this.operators,
    required this.choices,
  });

  RuleOperator? operatorFor(String value) =>
      operators.where((operator) => operator.value == value).firstOrNull;
}

enum RuleActionInput { none, text, select, tags, split }

class RuleActionOption {
  final String type;
  final String label;
  final RuleActionInput input;
  final List<RuleChoice> choices;

  const RuleActionOption({
    required this.type,
    required this.label,
    required this.input,
    required this.choices,
  });
}

/// What a rule can be made of. Kinds of parts that this app has no input for
/// are left out, so that rules with them are not offered for editing.
class RuleOptions {
  final Map<String, RuleConditionOption> conditions;
  final Map<String, RuleActionOption> actions;
  final List<RuleChoice> splitMerchants;
  final int minSplits;
  final int maxSplits;
  final List<RuleGroup> groups;

  const RuleOptions({
    required this.conditions,
    required this.actions,
    required this.splitMerchants,
    required this.minSplits,
    required this.maxSplits,
    required this.groups,
  });

  factory RuleOptions.fromJson(Map<String, dynamic> json) {
    final split = json['split'];
    final splitOptions = split is Map ? split : const <String, dynamic>{};
    final conditions = jsonMaps(json['conditions']).map(_condition).nonNulls;
    final actions = jsonMaps(json['actions']).map(_action).nonNulls;
    return RuleOptions(
      conditions: {for (final condition in conditions) condition.type: condition},
      actions: {for (final action in actions) action.type: action},
      splitMerchants: _choices(splitOptions['merchants']),
      minSplits: splitOptions['min_rows'] as int? ?? 2,
      maxSplits: splitOptions['max_rows'] as int? ?? 20,
      groups: [for (final group in jsonMaps(json['rule_groups'])) RuleGroup.fromJson(group)],
    );
  }

  List<RuleChoice> get categories => actions['set_transaction_category']?.choices ?? const [];
  List<RuleChoice> get tags => actions[RuleAction.tagsType]?.choices ?? const [];

  bool canEditCondition(RuleCondition condition) =>
      conditions[condition.type]?.operatorFor(condition.operator) != null;

  bool canEditGroup(RuleCondition condition) =>
      condition.isGroup && const {'and', 'or'}.contains(condition.operator);

  bool canEditAction(RuleAction action) {
    final option = actions[action.type];
    if (option == null) return false;
    return option.input != RuleActionInput.split || action.splits != null;
  }

  static RuleConditionOption? _condition(Map<String, dynamic> json) {
    final input = switch (json['value_type']) {
      'text' => RuleConditionInput.text,
      'number' => RuleConditionInput.number,
      'select' => RuleConditionInput.select,
      _ => null,
    };
    if (input == null) return null;
    return RuleConditionOption(
      type: '${json['condition_type']}',
      label: '${json['label']}',
      input: input,
      operators: [
        for (final operator in jsonMaps(json['operators']))
          RuleOperator(
            value: '${operator['value']}',
            label: '${operator['label']}',
            needsValue: operator['needs_value'] != false,
          ),
      ],
      choices: _choices(json['choices']),
    );
  }

  static RuleActionOption? _action(Map<String, dynamic> json) {
    final type = '${json['action_type']}';
    final input = switch (json['value_type']) {
      'function' => RuleActionInput.none,
      'text' => RuleActionInput.text,
      'select' => RuleActionInput.select,
      'multi_select' when type == RuleAction.tagsType => RuleActionInput.tags,
      'split' when type == RuleAction.splitType => RuleActionInput.split,
      _ => null,
    };
    if (input == null) return null;
    return RuleActionOption(
      type: type,
      label: '${json['label']}',
      input: input,
      choices: _choices(json['choices']),
    );
  }

  static List<RuleChoice> _choices(Object? json) =>
      [for (final choice in jsonMaps(json)) RuleChoice('${choice['value']}', '${choice['label']}')];
}

/// The name of the choice with this [value], or null when it is not offered.
String? choiceLabel(List<RuleChoice> choices, String? value) =>
    choices.where((choice) => choice.value == value).firstOrNull?.label;
