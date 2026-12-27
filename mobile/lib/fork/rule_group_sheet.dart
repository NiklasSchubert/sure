import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/sure_spacing.dart';
import 'form_sheet.dart';
import 'recurring_form_fields.dart';
import 'saving_sheet.dart';
import 'sheet_body.dart';
import 'strings/rule_strings.dart';
import 'unsaved_edits_guard.dart';

/// Asks for the name of a group. [onSave] completes with why it failed, or null.
Future<void> showRuleGroupSheet(
  BuildContext context, {
  required String title,
  String initialName = '',
  required Future<String?> Function(String name) onSave,
}) {
  return showFormSheet<void>(
    context,
    useSafeArea: true,
    builder: (_) => _RuleGroupSheet(title: title, initialName: initialName, onSave: onSave),
  );
}

class _RuleGroupSheet extends StatefulWidget {
  final String title;
  final String initialName;
  final Future<String?> Function(String name) onSave;

  const _RuleGroupSheet({
    required this.title,
    required this.initialName,
    required this.onSave,
  });

  @override
  State<_RuleGroupSheet> createState() => _RuleGroupSheetState();
}

class _RuleGroupSheetState extends State<_RuleGroupSheet> with SavingSheet {
  late final _nameController = TextEditingController(text: widget.initialName);
  bool _isNameMissing = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameController.text.trim();
    setState(() => _isNameMissing = name.isEmpty);
    if (name.isNotEmpty) closeOnceSaved(() => widget.onSave(name));
  }

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    return UnsavedEditsGuard(
      entries: [_nameController],
      hasUnsavedEdits: () => _nameController.text != widget.initialName,
      staysOpen: isSaving,
      child: SheetBody(
        title: widget.title,
        footer: SheetSaveButton(
          label: AppLocalizations.of(context).commonSave,
          isSaving: isSaving,
          failure: failure,
          onSave: _save,
        ),
        children: [
          TextField(
            controller: _nameController,
            autofocus: true,
            enabled: !isSaving,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: strings.groupName,
              errorText: _isNameMissing ? strings.nameMissing : null,
            ),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: SureSpacing.md),
          RecurringHint(strings.groupHint),
        ],
      ),
    );
  }
}
