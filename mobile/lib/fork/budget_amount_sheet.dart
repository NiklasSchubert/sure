import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'budget_money.dart';
import 'form_sheet.dart';
import 'minor_units.dart';
import 'saving_sheet.dart';
import 'strings/budget_strings.dart';
import 'unsaved_edits_guard.dart';

class BudgetAmountField {
  final String label;

  /// In minor units; null when nothing is budgeted yet.
  final int? initialCents;

  const BudgetAmountField({required this.label, required this.initialCents});
}

class BudgetSheetAction {
  final String label;
  final VoidCallback onSelected;

  const BudgetSheetAction({required this.label, required this.onSelected});
}

/// Asks for one amount in [currency] per field. Stays open until [save] has
/// saved them, and with the reason when it completes with one. [setting] saves
/// itself.
Future<void> showBudgetAmountSheet(
  BuildContext context, {
  required String title,
  required String currency,
  required List<BudgetAmountField> fields,
  required Future<String?> Function(List<BudgetMoney> amounts) save,
  Widget? setting,
  BudgetSheetAction? action,
}) {
  return showFormSheet<void>(
    context,
    builder: (context) => _BudgetAmountSheet(
      title: title,
      currency: currency,
      fields: fields,
      save: save,
      setting: setting,
      action: action,
    ),
  );
}

class _BudgetAmountSheet extends StatefulWidget {
  final String title;
  final String currency;
  final List<BudgetAmountField> fields;
  final Future<String?> Function(List<BudgetMoney> amounts) save;
  final Widget? setting;
  final BudgetSheetAction? action;

  const _BudgetAmountSheet({
    required this.title,
    required this.currency,
    required this.fields,
    required this.save,
    required this.setting,
    required this.action,
  });

  @override
  State<_BudgetAmountSheet> createState() => _BudgetAmountSheetState();
}

class _BudgetAmountSheetState extends State<_BudgetAmountSheet> with SavingSheet {
  late final List<TextEditingController> _controllers;
  bool _showErrors = false;

  @override
  void initState() {
    super.initState();
    _controllers = [
      for (final field in widget.fields) TextEditingController(text: _initialText(field.initialCents)),
    ];
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  String _initialText(int? cents) =>
      cents == null ? '' : BudgetMoney(cents, widget.currency).input;

  bool get _hasUnsavedEdits => widget.fields.indexed.any((entry) {
        final (index, field) = entry;
        return _controllers[index].text.trim() != _initialText(field.initialCents);
      });

  BudgetAmountInput _parse(String text) => text.trim().isEmpty
      ? BudgetMoney(0, widget.currency)
      : BudgetMoney.parse(text, widget.currency);

  String? _errorText(String text) {
    final strings = BudgetStrings.of(context);
    return switch (_parse(text)) {
      BudgetMoney() => null,
      BudgetAmountProblem.invalid => strings.amountNotValid,
      BudgetAmountProblem.tooPrecise =>
        strings.amountTooPrecise(storedDecimalsOf(widget.currency)),
    };
  }

  void _save() {
    final amounts = [for (final controller in _controllers) _parse(controller.text)];
    final valid = amounts.whereType<BudgetMoney>().toList();
    if (valid.length != amounts.length) {
      setState(() => _showErrors = true);
      return;
    }
    closeOnceSaved(() => widget.save(valid));
  }

  Future<void> _leaveThrough(BudgetSheetAction action) async {
    final navigator = Navigator.of(context);
    final leaves = !_hasUnsavedEdits || await confirmDiscard(context);
    if (!leaves || !mounted) return;
    navigator.pop();
    action.onSelected();
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: _controllers,
      hasUnsavedEdits: () => _hasUnsavedEdits,
      staysOpen: isSaving,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + keyboardInset),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            for (final (index, field) in widget.fields.indexed) ...[
              TextField(
                controller: _controllers[index],
                autofocus: index == 0,
                enabled: !isSaving,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: field.label,
                  errorText: _showErrors ? _errorText(_controllers[index].text) : null,
                ),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 16),
            ],
            if (widget.setting case final setting?) ...[
              AbsorbPointer(absorbing: isSaving, child: setting),
              const SizedBox(height: 16),
            ],
            SheetSaveButton(
              label: AppLocalizations.of(context).commonSave,
              isSaving: isSaving,
              failure: failure,
              onSave: _save,
            ),
            if (widget.action case final action?)
              TextButton(
                onPressed: isSaving ? null : () => _leaveThrough(action),
                child: Text(action.label),
              ),
          ],
        ),
      ),
    );
  }
}
