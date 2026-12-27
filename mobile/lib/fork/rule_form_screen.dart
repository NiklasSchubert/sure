import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../widgets/sure_card.dart';
import 'api/fork_api_client.dart';
import 'collapsing_page.dart';
import 'form_page.dart';
import 'list_page_parts.dart';
import 'merchant_cache.dart';
import 'recurring_form_fields.dart';
import 'rule_action_sheet.dart';
import 'rule_condition_sheet.dart';
import 'rule_descriptions.dart';
import 'rule_matches_sheet.dart';
import 'rule_options.dart';
import 'rule_service.dart';
import 'strings/rule_strings.dart';
import 'strings/transaction_edit_strings.dart';
import 'transaction_rule.dart';
import 'unsaved_edits_guard.dart';

/// Creates a rule, or edits [rule]. Pops with the [SavedRule].
class RuleFormScreen extends StatefulWidget {
  final TransactionRule? rule;
  final RuleService? service;
  final Future<String?> Function()? accessTokenLoader;

  const RuleFormScreen({super.key, this.rule, this.service, this.accessTokenLoader});

  @override
  State<RuleFormScreen> createState() => _RuleFormScreenState();
}

class _RuleFormScreenState extends State<RuleFormScreen> {
  static const _newGroup = 'new';

  late final RuleService _service = widget.service ?? RuleService();
  late TransactionRule? _rule = widget.rule;

  late final _nameController = TextEditingController(text: _rule?.name);
  final _groupNameController = TextEditingController();
  late List<RuleCondition> _conditions = _savedConditions;
  late List<RuleAction> _actions = _savedActions;
  late String? _effectiveDate = _rule?.effectiveDate;
  late String? _groupId = _rule?.groupId;
  late bool _stopsProcessing = _rule?.stopsProcessing ?? false;
  late bool _appliesImmediately = _rule?.appliesImmediately ?? false;

  RuleOptions? _options;
  ForkApiException? _loadFailure;
  bool _isSaving = false;
  String? _error;

  List<RuleCondition> get _savedConditions => _rule?.conditions ?? const [];
  List<RuleAction> get _savedActions => _rule?.actions ?? const [];

  @override
  void initState() {
    super.initState();
    if (MerchantCache.instance.merchants.isEmpty) unawaited(MerchantCache.instance.load());
    _loadOptions();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _groupNameController.dispose();
    super.dispose();
  }

  /// @throws [ForkApiException]
  Future<String> _accessToken() async {
    final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    final token = await loader();
    if (token == null) throw const ForkApiException(401);
    return token;
  }

  Future<void> _loadOptions() async {
    try {
      final options = await _service.fetchOptions(accessToken: await _accessToken());
      if (mounted) setState(() => _options = options);
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _loadFailure = e);
    }
  }

  /// What differs from the saved rule.
  Map<String, dynamic> _changes() {
    final name = _nameController.text.trim();
    final hasOtherConditions = !identical(_conditions, _savedConditions);
    final hasOtherActions = !identical(_actions, _savedActions);
    final version = _rule?.definitionVersion;
    return {
      if (name != (_rule?.name ?? '')) 'name': name,
      if (_effectiveDate != _rule?.effectiveDate) 'effective_date': _effectiveDate,
      if (_groupId == _newGroup)
        'new_rule_group_name': _groupNameController.text.trim()
      else if (_groupId != _rule?.groupId)
        'rule_group_id': _groupId,
      if (_stopsProcessing != (_rule?.stopsProcessing ?? false))
        'stop_processing': _stopsProcessing,
      if (_appliesImmediately != (_rule?.appliesImmediately ?? false))
        'apply_immediately': _appliesImmediately,
      if (hasOtherConditions) 'conditions': _conditionDefinitions(),
      if (hasOtherActions) 'actions': [for (final action in _actions) action.toDefinition()],
      if ((hasOtherConditions || hasOtherActions) && version != null)
        'definition_version': version,
    };
  }

  List<Map<String, dynamic>> _conditionDefinitions() =>
      [for (final condition in _conditions) condition.toDefinition()];

  String? _problem(RuleStrings strings) {
    if (_actions.isEmpty) return strings.actionMissing;
    final isGroupUnnamed = _groupId == _newGroup && _groupNameController.text.trim().isEmpty;
    return isGroupUnnamed ? '${strings.newGroup}: ${strings.nameMissing}' : null;
  }

  Future<void> _save() async {
    final strings = RuleStrings.of(context);
    final navigator = Navigator.of(context);
    final problem = _problem(strings);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    final changes = _changes();
    if (changes.isEmpty) {
      navigator.pop();
      return;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final saved = await _service.save(
        accessToken: await _accessToken(),
        id: _rule?.id,
        definition: changes,
      );
      if (mounted) navigator.pop(saved);
    } on ForkApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = strings.changeFailure(e);
      });
      if (e.errorCode == RuleService.ruleChanged) await _offerCurrentRule();
    }
  }

  Future<void> _offerCurrentRule() async {
    final strings = RuleStrings.of(context);
    final loads = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.ruleChanged),
        content: Text(strings.loadCurrentExplanation),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(TransactionEditStrings.of(context).keepEditing),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(strings.loadCurrent),
          ),
        ],
      ),
    );
    final id = _rule?.id;
    if (loads == true && id != null && mounted) await _loadCurrentRule(id);
  }

  Future<void> _loadCurrentRule(String id) async {
    final strings = RuleStrings.of(context);
    setState(() => _isSaving = true);
    try {
      final token = await _accessToken();
      final rule = await _service.fetchRule(accessToken: token, id: id);
      final options = await _service.fetchOptions(accessToken: token);
      if (mounted) _show(rule, options);
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _error = strings.loadFailure(e, strings.optionsFailed));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _show(TransactionRule rule, RuleOptions options) {
    _nameController.text = rule.name ?? '';
    _groupNameController.clear();
    setState(() {
      _rule = rule;
      _options = options;
      _conditions = rule.conditions;
      _actions = rule.actions;
      _effectiveDate = rule.effectiveDate;
      _groupId = rule.groupId;
      _stopsProcessing = rule.stopsProcessing;
      _appliesImmediately = rule.appliesImmediately;
      _error = null;
    });
  }

  void _showMatches() {
    final definition = {
      'conditions': _conditionDefinitions(),
      'effective_date': _effectiveDate,
    };
    showRuleMatches(
      context,
      title: RuleStrings.of(context).matches,
      load: () async => _service.preview(
        accessToken: await _accessToken(),
        id: _rule?.id,
        definition: definition,
      ),
    );
  }

  Future<void> _addCondition(RuleOptions options) async {
    final added = await showRuleConditionSheet(context, options: options);
    if (added != null && mounted) setState(() => _conditions = [..._conditions, added]);
  }

  Future<void> _addConditionGroup(RuleOptions options) async {
    final first = await showRuleConditionSheet(context, options: options);
    if (first == null || !mounted) return;
    final group = RuleCondition(type: RuleCondition.groupType, operator: 'or', parts: [first]);
    setState(() => _conditions = [..._conditions, group]);
  }

  void _replaceCondition(RuleCondition old, RuleCondition? replacement) {
    setState(() => _conditions = _replaced(_conditions, old, replacement));
  }

  Future<void> _addAction(RuleOptions options) async {
    final added = await showRuleActionSheet(
      context,
      options: options,
      usedTypes: {for (final action in _actions) action.type},
    );
    if (added == null || !mounted) return;
    setState(() {
      _actions = [..._actions, added];
      _error = null;
    });
  }

  Future<void> _editAction(RuleOptions options, RuleAction action) async {
    final edited = await showRuleActionSheet(
      context,
      options: options,
      usedTypes: {
        for (final other in _actions)
          if (other != action) other.type,
      },
      action: action,
    );
    if (edited != null && mounted) {
      setState(() => _actions = _replaced(_actions, action, edited));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    final title = _rule == null ? strings.newRule : strings.editRule;
    final options = _options;
    if (options == null) {
      return CollapsingPage(title: title, slivers: [PageFill(child: _buildMissing(strings))]);
    }

    return UnsavedEditsGuard(
      entries: [_nameController, _groupNameController],
      hasUnsavedEdits: () => _changes().isNotEmpty,
      staysOpen: _isSaving,
      child: FormPage(
        title: title,
        isLocked: _isSaving,
        saveBar: RecurringSaveBar(error: _error, isSaving: _isSaving, onSave: _save),
        children: [
          ..._conditionSection(options, strings),
          ..._actionSection(options, strings),
          SectionTitle(strings.details),
          ..._detailFields(options, strings),
        ],
      ),
    );
  }

  Widget _buildMissing(RuleStrings strings) {
    final failure = _loadFailure;
    if (failure == null) return const CircularProgressIndicator();
    return PageMessage.failed(
      isOffline: failure.isNetworkError,
      message: strings.loadFailure(failure, strings.optionsFailed),
      onRetry: _loadOptions,
    );
  }

  List<Widget> _conditionSection(RuleOptions options, RuleStrings strings) => [
        SectionTitle(strings.ifTitle),
        RecurringHint(_conditions.isEmpty ? strings.noConditions : strings.allHaveToMatch),
        const SizedBox(height: SureSpacing.md),
        for (final condition in _conditions)
          Padding(
            padding: const EdgeInsets.only(bottom: SureSpacing.md),
            child: SureCard(
              padding: EdgeInsets.zero,
              child: options.canEditGroup(condition)
                  ? _ConditionGroupRows(
                      group: condition,
                      options: options,
                      onChanged: (changed) => _replaceCondition(condition, changed),
                    )
                  : _ConditionRow(
                      condition: condition,
                      options: options,
                      onChanged: (changed) => _replaceCondition(condition, changed),
                    ),
            ),
          ),
        _AddButton(label: strings.addCondition, onPressed: () => _addCondition(options)),
        _AddButton(
          label: strings.addConditionGroup,
          onPressed: () => _addConditionGroup(options),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _showMatches,
            icon: const Icon(Icons.manage_search),
            label: Text(strings.showMatches),
          ),
        ),
      ];

  List<Widget> _actionSection(RuleOptions options, RuleStrings strings) => [
        SectionTitle(strings.thenTitle),
        if (_actions.isEmpty) RecurringHint(strings.noActions),
        for (final action in _actions)
          Padding(
            padding: const EdgeInsets.only(bottom: SureSpacing.md),
            child: SureCard(
              padding: EdgeInsets.zero,
              child: _PartRow(
                text: strings.describeAction(action, options: options),
                // The app knows it, only its AI provider is missing on the server
                lockedHint: strings.actionName(action.type) != null &&
                        !options.actions.containsKey(action.type)
                    ? strings.unavailableAction
                    : strings.lockedPart,
                onEdit: options.canEditAction(action) ? () => _editAction(options, action) : null,
                onRemove: strings.actionName(action.type) == null
                    ? null
                    : () => setState(() => _actions = _replaced(_actions, action, null)),
              ),
            ),
          ),
        if (_actions.length < options.actions.length)
          _AddButton(label: strings.addAction, onPressed: () => _addAction(options)),
      ];

  List<Widget> _detailFields(RuleOptions options, RuleStrings strings) {
    final groupNames = {
      null: strings.noGroup,
      for (final group in options.groups) group.id: group.name,
      _newGroup: strings.newGroup,
    };
    return [
      TextField(
        controller: _nameController,
        decoration: InputDecoration(labelText: strings.ruleName),
        textCapitalization: TextCapitalization.sentences,
      ),
      const SizedBox(height: SureSpacing.xl),
      RecurringDateField(
        label: strings.startingFrom,
        date: DateTime.tryParse(_effectiveDate ?? ''),
        onPicked: (date) => setState(() => _effectiveDate = _isoDate(date)),
        onCleared: () => setState(() => _effectiveDate = null),
      ),
      const SizedBox(height: SureSpacing.xl),
      RecurringSelect<String?>(
        label: strings.group,
        // Someone can have deleted the group meanwhile
        selected: groupNames.containsKey(_groupId) ? _groupId : null,
        options: groupNames,
        onSelected: (id) => setState(() => _groupId = id),
      ),
      if (_groupId == _newGroup) ...[
        const SizedBox(height: SureSpacing.xl),
        TextField(
          controller: _groupNameController,
          decoration: InputDecoration(labelText: strings.groupName),
          textCapitalization: TextCapitalization.sentences,
        ),
      ],
      const SizedBox(height: SureSpacing.xl),
      SureCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            SwitchListTile(
              title: Text(strings.stopProcessing),
              subtitle: Text(strings.stopProcessingHint),
              value: _stopsProcessing,
              onChanged: (stops) => setState(() => _stopsProcessing = stops),
            ),
            SwitchListTile(
              title: Text(strings.applyImmediately),
              subtitle: Text(strings.applyImmediatelyHint),
              value: _appliesImmediately,
              onChanged: (applies) => setState(() => _appliesImmediately = applies),
            ),
          ],
        ),
      ),
    ];
  }
}

String _isoDate(DateTime date) => date.toIso8601String().split('T').first;

/// [list] with [replacement] in place of [old], or without it for null.
List<T> _replaced<T extends Object>(List<T> list, T old, T? replacement) => [
      for (final entry in list)
        if (!identical(entry, old)) entry else if (replacement != null) replacement,
    ];

class _AddButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const _AddButton({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.add),
        label: Text(label),
      ),
    );
  }
}

/// A condition or an action. Without [onEdit] it is only shown.
class _PartRow extends StatelessWidget {
  final String text;
  final String lockedHint;
  final VoidCallback? onEdit;
  final VoidCallback? onRemove;

  const _PartRow({
    required this.text,
    required this.lockedHint,
    required this.onEdit,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    final onRemove = this.onRemove;
    return ListTile(
      title: Text(text),
      subtitle: onEdit == null
          ? Text(lockedHint, style: TextStyle(color: palette.textSecondary))
          : null,
      onTap: onEdit,
      trailing: onRemove == null
          ? Icon(Icons.lock_outline, color: palette.textSecondary)
          : IconButton(
              icon: const Icon(Icons.close),
              tooltip: RuleStrings.of(context).removePart(text),
              onPressed: onRemove,
            ),
    );
  }
}

class _ConditionRow extends StatelessWidget {
  final RuleCondition condition;
  final RuleOptions options;

  /// Gets null to remove it.
  final ValueChanged<RuleCondition?> onChanged;

  const _ConditionRow({
    required this.condition,
    required this.options,
    required this.onChanged,
  });

  Future<void> _edit(BuildContext context) async {
    final edited = await showRuleConditionSheet(context, options: options, condition: condition);
    if (edited != null && context.mounted) onChanged(edited);
  }

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    final canEdit = options.canEditCondition(condition);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    return _PartRow(
      text: strings.describeCondition(condition, options: options, hideAmounts: hideAmounts),
      lockedHint: strings.lockedPart,
      onEdit: canEdit ? () => _edit(context) : null,
      onRemove: canEdit ? () => onChanged(null) : null,
    );
  }
}

class _ConditionGroupRows extends StatelessWidget {
  final RuleCondition group;
  final RuleOptions options;

  /// Gets null once the group has no conditions left.
  final ValueChanged<RuleCondition?> onChanged;

  const _ConditionGroupRows({
    required this.group,
    required this.options,
    required this.onChanged,
  });

  Future<void> _add(BuildContext context) async {
    final added = await showRuleConditionSheet(context, options: options);
    if (added != null && context.mounted) onChanged(group.withParts([...group.parts, added]));
  }

  void _replace(RuleCondition part, RuleCondition? replacement) {
    final parts = _replaced(group.parts, part, replacement);
    onChanged(parts.isEmpty ? null : group.withParts(parts));
  }

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(SureSpacing.lg),
          child: SegmentedButton<String>(
            segments: [
              for (final operator in const ['or', 'and'])
                ButtonSegment(
                  value: operator,
                  label: Text(
                    strings.groupOperator(operator) ?? '',
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
            selected: {group.operator},
            showSelectedIcon: false,
            onSelectionChanged: (selected) => onChanged(
              RuleCondition(
                id: group.id,
                type: group.type,
                operator: selected.single,
                parts: group.parts,
              ),
            ),
          ),
        ),
        for (final part in group.parts)
          _ConditionRow(
            condition: part,
            options: options,
            onChanged: (changed) => _replace(part, changed),
          ),
        Padding(
          padding: const EdgeInsets.only(left: SureSpacing.xs, bottom: SureSpacing.xs),
          child: _AddButton(label: strings.addCondition, onPressed: () => _add(context)),
        ),
      ],
    );
  }
}
