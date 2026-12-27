import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/privacy_provider.dart';
import '../theme/sure_spacing.dart';
import '../widgets/sure_card.dart';
import 'form_sheet.dart';
import 'recurring_form_fields.dart';
import 'rule_choice_fields.dart';
import 'rule_descriptions.dart';
import 'rule_options.dart';
import 'rule_split_sheet.dart';
import 'sheet_body.dart';
import 'strings/rule_strings.dart';
import 'transaction_rule.dart';
import 'unsaved_edits_guard.dart';

/// Completes with a new action, or [action] as changed. Null when nothing was
/// entered. A rule has each kind of action once, so [usedTypes] are left out.
Future<RuleAction?> showRuleActionSheet(
  BuildContext context, {
  required RuleOptions options,
  required Set<String> usedTypes,
  RuleAction? action,
}) {
  return showFormSheet<RuleAction>(
    context,
    useSafeArea: true,
    builder: (_) => _RuleActionSheet(
      options: options,
      offered: [
        for (final option in options.actions.values)
          if (!usedTypes.contains(option.type)) option,
      ],
      action: action,
    ),
  );
}

class _RuleActionSheet extends StatefulWidget {
  final RuleOptions options;
  final List<RuleActionOption> offered;
  final RuleAction? action;

  const _RuleActionSheet({required this.options, required this.offered, required this.action});

  @override
  State<_RuleActionSheet> createState() => _RuleActionSheetState();
}

class _RuleActionSheetState extends State<_RuleActionSheet> {
  static const _wholePercent = 100;
  static const _percentTolerance = 0.01;

  late RuleActionOption _option =
      widget.options.actions[widget.action?.type] ?? widget.offered.first;
  late final String _initialText =
      _option.input == RuleActionInput.text ? widget.action?.value ?? '' : '';
  late final _textController = TextEditingController(text: _initialText);
  late List<RuleSplit> _splits = widget.action?.splits ?? const [];
  RuleChoice? _choice;
  List<RuleChoice> _tags = const [];
  bool _isEdited = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isEdited) _readSavedChoices(RuleStrings.of(context));
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  void _readSavedChoices(RuleStrings strings) {
    final action = widget.action;
    final value = action?.value;
    if (action == null || value == null || value.isEmpty) return;
    if (_option.input == RuleActionInput.select) {
      _choice = RuleChoice(value, action.valueLabel ?? strings.hiddenChoice);
    }
    if (_option.input == RuleActionInput.tags) {
      _tags = [
        for (final id in value.split(','))
          if (choiceLabel(_option.choices, id) case final label?) RuleChoice(id, label),
      ];
    }
  }

  void _edit(VoidCallback change) => setState(() {
        change();
        _isEdited = true;
        _error = null;
      });

  void _chooseType(String type) {
    final option = widget.options.actions[type];
    if (option == null || option == _option) return;
    _edit(() {
      _option = option;
      _choice = null;
    });
  }

  String? _problem(RuleStrings strings) {
    switch (_option.input) {
      case RuleActionInput.none:
        return null;
      case RuleActionInput.text:
        return _textController.text.trim().isEmpty ? strings.valueMissing : null;
      case RuleActionInput.select:
        return _choice == null ? strings.choiceMissing : null;
      case RuleActionInput.tags:
        return _tags.isEmpty ? strings.choiceMissing : null;
      case RuleActionInput.split:
        return _splitProblem(strings);
    }
  }

  String? _splitProblem(RuleStrings strings) {
    final minSplits = widget.options.minSplits;
    if (_splits.length < minSplits) return strings.splitsMissing(minSplits);

    final percentages = _splits.where((split) => !split.isFixed);
    final total = percentages.fold(0.0, (sum, split) => sum + (double.tryParse(split.share) ?? 0));
    final addsUp = percentages.isEmpty || (total - _wholePercent).abs() <= _percentTolerance;
    return addsUp ? null : strings.splitTotalInvalid;
  }

  void _apply() {
    final problem = _problem(RuleStrings.of(context));
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    final isSplit = _option.input == RuleActionInput.split;
    Navigator.of(context).pop(
      RuleAction(
        id: widget.action?.id,
        type: _option.type,
        value: switch (_option.input) {
          RuleActionInput.text => _textController.text.trim(),
          RuleActionInput.select => _choice?.value,
          RuleActionInput.tags => _tags.map((tag) => tag.value).join(','),
          RuleActionInput.none || RuleActionInput.split => null,
        },
        valueLabel: switch (_option.input) {
          RuleActionInput.select => _choice?.label,
          RuleActionInput.tags => _tags.map((tag) => tag.label).join(', '),
          _ => null,
        },
        splits: isSplit ? _splits : null,
      ),
    );
  }

  Future<void> _editSplit([int? index]) async {
    final edited = await showRuleSplitSheet(
      context,
      options: widget.options,
      split: index == null ? null : _splits[index],
    );
    if (edited == null || !mounted) return;
    _edit(
      () => _splits = index == null
          ? [..._splits, edited]
          : [for (final (i, split) in _splits.indexed) i == index ? edited : split],
    );
  }

  void _removeSplit(int index) => _edit(
        () => _splits = [
          for (final (i, split) in _splits.indexed)
            if (i != index) split,
        ],
      );

  Widget _splitRows(RuleStrings strings) {
    final error = _error;
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SureSpacing.md,
      children: [
        RecurringHint(strings.splitHint),
        for (final (index, split) in _splits.indexed)
          SureCard(
            elevated: false,
            padding: EdgeInsets.zero,
            child: ListTile(
              title: Text(strings.describeSplit(split, hideAmounts: hideAmounts)),
              subtitle: _splitSubtitle(split),
              onTap: () => _editSplit(index),
              trailing: IconButton(
                icon: const Icon(Icons.close),
                tooltip: strings.removePart(split.name),
                onPressed: () => _removeSplit(index),
              ),
            ),
          ),
        if (error != null)
          Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (_splits.length < widget.options.maxSplits)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _editSplit,
              icon: const Icon(Icons.add),
              label: Text(strings.addSplit),
            ),
          ),
      ],
    );
  }

  Widget? _splitSubtitle(RuleSplit split) {
    final names = [
      choiceLabel(widget.options.categories, split.categoryId),
      choiceLabel(widget.options.splitMerchants, split.merchantId),
      for (final id in split.tagIds) choiceLabel(widget.options.tags, id),
    ].nonNulls;
    return names.isEmpty ? null : Text(names.join(' · '));
  }

  Widget? _valueField(RuleStrings strings) => switch (_option.input) {
        RuleActionInput.none => null,
        RuleActionInput.text => TextField(
            controller: _textController,
            decoration: InputDecoration(labelText: strings.valueLabel, errorText: _error),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
        RuleActionInput.select => RuleChoiceField(
            partType: _option.type,
            label: strings.valueLabel,
            choices: _option.choices,
            chosen: _choice,
            onPicked: (choice) => _edit(() => _choice = choice),
            error: _error,
          ),
        RuleActionInput.tags => RuleTagsField(
            choices: _option.choices,
            chosen: _tags,
            onPicked: (tags) => _edit(() => _tags = tags),
            error: _error,
          ),
        RuleActionInput.split => _splitRows(strings),
      };

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    final valueField = _valueField(strings);
    return UnsavedEditsGuard(
      entries: [_textController],
      hasUnsavedEdits: () => _isEdited || _textController.text != _initialText,
      child: SheetBody(
        title: strings.action,
        footer: FilledButton(onPressed: _apply, child: Text(strings.done)),
        children: [
          RecurringSelect<String>(
            label: strings.action,
            selected: _option.type,
            options: {
              for (final option in widget.offered)
                option.type: strings.actionName(option.type) ?? option.label,
            },
            onSelected: _chooseType,
          ),
          if (valueField != null) ...[
            const SizedBox(height: SureSpacing.xl),
            valueField,
          ],
        ],
      ),
    );
  }
}
