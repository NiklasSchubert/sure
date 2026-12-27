import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'decimal_text.dart';
import 'form_sheet.dart';
import 'recurring_form_fields.dart';
import 'rule_choice_fields.dart';
import 'rule_options.dart';
import 'sheet_body.dart';
import 'strings/rule_strings.dart';
import 'transaction_rule.dart';
import 'unsaved_edits_guard.dart';

/// Completes with a new split, or [split] as changed. Null when nothing was
/// entered.
Future<RuleSplit?> showRuleSplitSheet(
  BuildContext context, {
  required RuleOptions options,
  RuleSplit? split,
}) {
  return showFormSheet<RuleSplit>(
    context,
    useSafeArea: true,
    builder: (_) => _RuleSplitSheet(options: options, split: split),
  );
}

class _RuleSplitSheet extends StatefulWidget {
  final RuleOptions options;
  final RuleSplit? split;

  const _RuleSplitSheet({required this.options, required this.split});

  @override
  State<_RuleSplitSheet> createState() => _RuleSplitSheetState();
}

class _RuleSplitSheetState extends State<_RuleSplitSheet> {
  late final String _initialName = widget.split?.name ?? '';
  late final String _initialShare = decimalInput(widget.split?.share ?? '');
  late final _nameController = TextEditingController(text: _initialName);
  late final _shareController =
      TextEditingController(text: widget.split == null ? '' : _initialShare);
  late String _type = widget.split?.type ?? RuleSplit.percentage;
  late String? _categoryId = widget.split?.categoryId;
  late String? _merchantId = widget.split?.merchantId;
  late List<RuleChoice> _tags = [
    for (final id in widget.split?.tagIds ?? const <String>[])
      if (choiceLabel(widget.options.tags, id) case final label?) RuleChoice(id, label),
  ];
  bool _isEdited = false;
  bool _showsProblems = false;

  bool get _hasUnsavedEdits {
    final savedShare = widget.split == null ? '' : _initialShare;
    return _isEdited || _nameController.text != _initialName || _shareController.text != savedShare;
  }

  /// As the server reads it, or null when it is no share.
  String? get _share {
    final share = parseDecimalInput(_shareController.text);
    final isPositive = share != null && !isNegativeDecimal(share) && !isZeroDecimal(share);
    return isPositive ? share : null;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _shareController.dispose();
    super.dispose();
  }

  void _edit(VoidCallback change) => setState(() {
        change();
        _isEdited = true;
      });

  void _apply() {
    final name = _nameController.text.trim();
    final share = _share;
    if (name.isEmpty || share == null) {
      setState(() => _showsProblems = true);
      return;
    }
    Navigator.of(context).pop(
      RuleSplit(
        type: _type,
        name: name,
        share: share,
        categoryId: _categoryId,
        merchantId: _merchantId,
        tagIds: [for (final tag in _tags) tag.value],
      ),
    );
  }

  RuleChoice? _chosen(List<RuleChoice> choices, String? id, RuleStrings strings) =>
      id == null ? null : RuleChoice(id, choiceLabel(choices, id) ?? strings.hiddenChoice);

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    final options = widget.options;
    final typeNames = {
      RuleSplit.percentage: strings.percentage,
      RuleSplit.fixed: strings.fixedAmount,
    };
    final isNameMissing = _showsProblems && _nameController.text.trim().isEmpty;
    final isShareInvalid = _showsProblems && _share == null;

    return UnsavedEditsGuard(
      entries: [_nameController, _shareController],
      hasUnsavedEdits: () => _hasUnsavedEdits,
      child: SheetBody(
        title: strings.split,
        footer: FilledButton(onPressed: _apply, child: Text(strings.done)),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: SureSpacing.xl,
            children: [
              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: strings.splitName,
                  errorText: isNameMissing ? strings.nameMissing : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
              RecurringSelect<String>(
                label: strings.splitType,
                selected: _type,
                options: typeNames,
                onSelected: (type) => _edit(() => _type = type),
              ),
              TextField(
                controller: _shareController,
                decoration: InputDecoration(
                  labelText: typeNames[_type],
                  errorText: isShareInvalid ? strings.numberInvalid : null,
                ),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              RuleCategoryField(
                choices: options.categories,
                chosen: _chosen(options.categories, _categoryId, strings),
                noneLabel: strings.uncategorized,
                onPicked: (category) => _edit(() => _categoryId = category?.value),
              ),
              RuleMerchantField(
                choices: options.splitMerchants,
                chosen: _chosen(options.splitMerchants, _merchantId, strings),
                onPicked: (merchant) => _edit(() => _merchantId = merchant.value),
                onRemoved: () => _edit(() => _merchantId = null),
              ),
              RuleTagsField(
                choices: options.tags,
                chosen: _tags,
                onPicked: (tags) => _edit(() => _tags = tags),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
