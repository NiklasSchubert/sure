import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'decimal_text.dart';
import 'form_sheet.dart';
import 'recurring_form_fields.dart';
import 'rule_choice_fields.dart';
import 'rule_descriptions.dart';
import 'rule_options.dart';
import 'sheet_body.dart';
import 'strings/rule_strings.dart';
import 'transaction_rule.dart';
import 'unsaved_edits_guard.dart';

/// Completes with a new condition, or [condition] as changed. Null when nothing
/// was entered.
Future<RuleCondition?> showRuleConditionSheet(
  BuildContext context, {
  required RuleOptions options,
  RuleCondition? condition,
}) {
  return showFormSheet<RuleCondition>(
    context,
    useSafeArea: true,
    builder: (_) => _RuleConditionSheet(options: options, condition: condition),
  );
}

class _RuleConditionSheet extends StatefulWidget {
  final RuleOptions options;
  final RuleCondition? condition;

  const _RuleConditionSheet({required this.options, required this.condition});

  @override
  State<_RuleConditionSheet> createState() => _RuleConditionSheetState();
}

class _RuleConditionSheetState extends State<_RuleConditionSheet> {
  static const _regexOperator = 'matches_regex';

  late RuleConditionOption _option =
      widget.options.conditions[widget.condition?.type] ?? widget.options.conditions.values.first;
  late RuleOperator _operator =
      _option.operatorFor(widget.condition?.operator ?? '') ?? _option.operators.first;
  late final String _initialText = _savedText();
  late final _textController = TextEditingController(text: _initialText);
  RuleChoice? _choice;
  bool _isEdited = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isEdited) _choice = _savedChoice(RuleStrings.of(context));
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  String _savedText() {
    final value = widget.condition?.value ?? '';
    return switch (_option.input) {
      RuleConditionInput.text => value,
      RuleConditionInput.number => double.tryParse(value) == null ? value : decimalInput(value),
      RuleConditionInput.select => '',
    };
  }

  RuleChoice? _savedChoice(RuleStrings strings) {
    final condition = widget.condition;
    final value = condition?.value;
    if (condition == null || value == null || value.isEmpty) return null;
    final label = strings.transactionTypeIn(condition) ?? condition.valueLabel;
    return RuleChoice(value, label ?? strings.hiddenChoice);
  }

  void _edit(VoidCallback change) => setState(() {
        change();
        _isEdited = true;
        _error = null;
      });

  void _chooseType(String type) {
    final option = widget.options.conditions[type];
    if (option == null || option == _option) return;
    _edit(() {
      if (option.input != _option.input) _textController.clear();
      _choice = null;
      _option = option;
      _operator = option.operatorFor(_operator.value) ?? option.operators.first;
    });
  }

  void _apply() {
    final strings = RuleStrings.of(context);
    final typed = _textController.text;
    final value = switch (_option.input) {
      _ when !_operator.needsValue => null,
      // Spaces are part of a pattern
      RuleConditionInput.text => _operator.value == _regexOperator ? typed : typed.trim(),
      RuleConditionInput.number => parseDecimalInput(typed),
      RuleConditionInput.select => _choice?.value,
    };

    final isMissing = _operator.needsValue && (value == null || value.isEmpty);
    if (isMissing) {
      setState(
        () => _error = switch (_option.input) {
          RuleConditionInput.text => strings.valueMissing,
          RuleConditionInput.number => strings.numberInvalid,
          RuleConditionInput.select => strings.choiceMissing,
        },
      );
      return;
    }

    Navigator.of(context).pop(
      RuleCondition(
        id: widget.condition?.id,
        type: _option.type,
        operator: _operator.value,
        value: value,
        valueLabel: _option.input == RuleConditionInput.select ? _choice?.label : null,
      ),
    );
  }

  List<RuleChoice> _choices(RuleStrings strings) => [
        for (final choice in _option.choices)
          RuleChoice(
            choice.value,
            _option.type == 'transaction_type'
                ? strings.transactionType(choice.value) ?? choice.label
                : choice.label,
          ),
      ];

  Widget _valueField(RuleStrings strings) {
    if (_option.input == RuleConditionInput.select) {
      return RuleChoiceField(
        partType: _option.type,
        label: strings.conditionName(_option.type) ?? _option.label,
        choices: _choices(strings),
        chosen: _choice,
        onPicked: (choice) => _edit(() => _choice = choice),
        error: _error,
      );
    }
    final isNumber = _option.input == RuleConditionInput.number;
    return TextField(
      controller: _textController,
      decoration: InputDecoration(
        labelText: strings.valueLabel,
        helperText: _option.type == 'transaction_additional_detail' ? strings.detailHint : null,
        helperMaxLines: 2,
        errorText: _error,
      ),
      autocorrect: false,
      keyboardType: isNumber ? const TextInputType.numberWithOptions(decimal: true) : null,
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    return UnsavedEditsGuard(
      entries: [_textController],
      hasUnsavedEdits: () => _isEdited || _textController.text != _initialText,
      child: SheetBody(
        title: strings.condition,
        footer: FilledButton(onPressed: _apply, child: Text(strings.done)),
        children: [
          RecurringSelect<String>(
            label: strings.field,
            selected: _option.type,
            options: {
              for (final option in widget.options.conditions.values)
                option.type: strings.conditionName(option.type) ?? option.label,
            },
            onSelected: _chooseType,
          ),
          const SizedBox(height: SureSpacing.xl),
          RecurringSelect<String>(
            label: strings.comparison,
            selected: _operator.value,
            options: {
              for (final operator in _option.operators)
                operator.value: strings.operatorName(operator.value) ?? operator.label,
            },
            onSelected: (value) => _edit(
              () => _operator = _option.operatorFor(value) ?? _operator,
            ),
          ),
          if (_operator.needsValue) ...[
            const SizedBox(height: SureSpacing.xl),
            _valueField(strings),
          ],
        ],
      ),
    );
  }
}
