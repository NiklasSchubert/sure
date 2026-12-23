import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/categories_provider.dart';
import 'category_cache.dart';
import 'category_picker_sheet.dart';
import 'recurring_form_fields.dart';
import 'strings/transfer_strings.dart';
import 'transfer_service.dart';
import 'transfer_tags_field.dart';

/// Sends the changed fields and returns what went wrong, null when nothing did.
typedef SaveTransferDetails = Future<String?> Function(Map<String, Object?> fields);

/// Whether a page showing the transaction with [transactionId] is out of date
/// once [changes] to its transfer are saved.
bool changesTransaction(
  Map<String, Object?> changes, {
  required TransferDetails details,
  required String transactionId,
}) {
  final isOutflow = details.outflow?.id == transactionId;
  final changesOutflow =
      changes.containsKey('category_id') || changes.containsKey('investment_contribution');
  return changes.containsKey('tag_ids') || (isOutflow && changesOutflow);
}

/// Edits what the user may change on a transfer. Completes once the sheet is
/// closed, saved or not.
Future<void> showTransferEditSheet(
  BuildContext context, {
  required TransferDetails details,
  required SaveTransferDetails save,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _TransferEditSheet(
      details: details,
      save: save,
    ),
  );
}

class _TransferEditSheet extends StatefulWidget {
  final TransferDetails details;
  final SaveTransferDetails save;

  const _TransferEditSheet({
    required this.details,
    required this.save,
  });

  @override
  State<_TransferEditSheet> createState() => _TransferEditSheetState();
}

class _TransferEditSheetState extends State<_TransferEditSheet> {
  late final _notes = TextEditingController(text: widget.details.notes);
  late String? _categoryId = widget.details.categoryId;
  late String? _categoryName = widget.details.categoryName;
  late Set<String> _tagIds = widget.details.tagIds.toSet();
  late bool _isContribution = widget.details.isInvestmentContribution;
  bool _isSaving = false;
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Map<String, Object?> _changes() {
    final details = widget.details;
    final notes = _notes.text.trim();
    return {
      if (notes != (details.notes ?? '')) 'notes': notes,
      if (_categoryId != details.categoryId) 'category_id': _categoryId,
      if (!setEquals(_tagIds, details.tagIds.toSet())) 'tag_ids': _tagIds.toList(),
      if (_isContribution != details.isInvestmentContribution)
        'investment_contribution': _isContribution,
    };
  }

  Future<void> _pickCategory() async {
    final fetched = context.read<CategoriesProvider>().categories;
    final picked = await showCategoryPicker(
      context,
      categories: fetched.isNotEmpty ? fetched : CategoryCache.instance.categories,
      selectedCategoryId: _categoryId,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _categoryId = picked.categoryId;
      _categoryName = picked.category?.displayName;
    });
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final changes = _changes();
    if (changes.isEmpty) {
      navigator.pop();
      return;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });
    final error = await widget.save(changes);
    if (error == null) {
      if (route != null && route.isCurrent) navigator.pop();
      return;
    }
    // Dragging closes the sheet even while it saves
    final isOpen = mounted && (route?.isActive ?? false);
    if (!isOpen) {
      messenger.showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    setState(() {
      _isSaving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = TransferStrings.of(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final details = widget.details;

    return PopScope(
      canPop: !_isSaving,
      child: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: keyboardInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AbsorbPointer(
                absorbing: _isSaving,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    Text(strings.editTransfer, style: Theme.of(context).textTheme.titleMedium),
                    if (details.canUpdate && details.takesCategory)
                      RecurringTapField(
                        label: strings.category,
                        text: _categoryName ?? strings.uncategorized,
                        icon: Icons.arrow_drop_down,
                        onTap: _pickCategory,
                      ),
                    if (details.canUpdate && details.isContributionSwitchable)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(strings.investmentContribution),
                        subtitle: Text(strings.investmentContributionHint),
                        value: _isContribution,
                        onChanged: (enabled) => setState(() => _isContribution = enabled),
                      ),
                    if (details.canUpdateTags)
                      TransferTagsField(
                        selectedIds: _tagIds,
                        namesById: details.tagNamesById,
                        onPicked: (ids) => setState(() => _tagIds = ids),
                      ),
                    if (details.canUpdate)
                      TextField(
                        controller: _notes,
                        textCapitalization: TextCapitalization.sentences,
                        minLines: 2,
                        maxLines: 6,
                        decoration: InputDecoration(labelText: strings.notes),
                      ),
                  ],
                ),
              ),
            ),
            RecurringSaveBar(error: _error, isSaving: _isSaving, onSave: _save),
          ],
        ),
      ),
    );
  }
}
