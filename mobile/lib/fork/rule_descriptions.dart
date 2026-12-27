import '../utils/money_masker.dart';
import 'decimal_text.dart';
import 'rule_options.dart';
import 'strings/rule_strings.dart';
import 'transaction_rule.dart';

const _operatorsWithoutValue = {'is_null', 'is_not_null'};
const _choiceConditions = {
  'transaction_merchant',
  'transaction_category',
  'transaction_tag',
  'transaction_account',
};

/// Puts a rule into words. [options] names what this app has no words for.
extension RuleDescriptions on RuleStrings {
  String describeCondition(
    RuleCondition condition, {
    RuleOptions? options,
    bool hideAmounts = false,
  }) {
    if (condition.isGroup) {
      final parts = condition.parts.map(
        (part) => describeCondition(part, options: options, hideAmounts: hideAmounts),
      );
      return '${groupOperator(condition.operator) ?? condition.operator}: ${parts.join(', ')}';
    }

    final option = options?.conditions[condition.type];
    final operator = condition.operator;
    return [
      conditionName(condition.type) ?? option?.label ?? condition.type,
      operatorName(operator) ?? option?.operatorFor(operator)?.label ?? operator,
      if (!_operatorsWithoutValue.contains(operator))
        _conditionValue(condition, hideAmounts: hideAmounts),
    ].join(' ');
  }

  String _conditionValue(RuleCondition condition, {required bool hideAmounts}) {
    final value = condition.value ?? '';
    if (_choiceConditions.contains(condition.type)) return condition.valueLabel ?? hiddenChoice;
    if (condition.type == 'transaction_amount') {
      final amount = double.tryParse(value) == null ? value : formatDecimal(value);
      return MoneyMasker.mask(amount, hidden: hideAmounts);
    }
    return transactionTypeIn(condition) ?? quoted(value);
  }

  String? transactionTypeIn(RuleCondition condition) =>
      condition.type == 'transaction_type' ? transactionType(condition.value) : null;

  String describeAction(RuleAction action, {RuleOptions? options}) {
    final name = actionName(action.type) ?? options?.actions[action.type]?.label ?? action.type;
    final splits = action.splits;
    if (splits != null) return '$name: ${splitCount(splits.length)}';

    final value = action.value;
    final hasReadableValue = value != null && value.isNotEmpty && action.type != RuleAction.splitType;
    if (!hasReadableValue) return name;
    if (action.type == 'set_transaction_name') return '$name: ${quoted(value)}';
    return '$name: ${action.valueLabel ?? hiddenChoice}';
  }

  /// All conditions in one line, or null without any.
  String? describeConditions(TransactionRule rule, {required bool hideAmounts}) => _joined([
        for (final condition in rule.conditions)
          describeCondition(condition, hideAmounts: hideAmounts),
      ]);

  String? describeActions(TransactionRule rule) =>
      _joined([for (final action in rule.actions) describeAction(action)]);

  String? _joined(List<String> parts) => switch (parts) {
        [] => null,
        [final only] => only,
        [final first, ...final others] => '$first ${moreParts(others.length)}',
      };

  String describeSplit(RuleSplit split, {required bool hideAmounts}) {
    final share = decimalInput(split.share);
    if (!split.isFixed) return '${split.name}: $share %';
    return '${split.name}: ${MoneyMasker.mask(share, hidden: hideAmounts)}';
  }

  /// Its name, and what its conditions and actions are about.
  String searchText(TransactionRule rule, {required bool hideAmounts}) => [
        rule.name ?? '',
        for (final condition in rule.conditions)
          ..._searchedParts(condition, hideAmounts: hideAmounts),
        for (final action in rule.actions) ...[
          describeAction(action),
          for (final split in action.splits ?? const <RuleSplit>[]) split.name,
        ],
      ].join(' ');

  Iterable<String> _searchedParts(RuleCondition condition, {required bool hideAmounts}) {
    if (condition.isGroup) {
      return condition.parts.expand((part) => _searchedParts(part, hideAmounts: hideAmounts));
    }
    return [
      conditionName(condition.type) ?? condition.type,
      if (!_operatorsWithoutValue.contains(condition.operator))
        _conditionValue(condition, hideAmounts: hideAmounts),
    ];
  }
}
