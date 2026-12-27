import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/offline_transaction.dart';
import '../providers/auth_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/connectivity_service.dart';
import '../theme/sure_spacing.dart';
import 'account_recalculation.dart';
import 'api/fork_api_client.dart';
import 'form_sheet.dart';
import 'recurring_form_fields.dart';
import 'saving_sheet.dart';
import 'sheet_body.dart';
import 'strings/bulk_edit_strings.dart';
import 'transaction_edit_publisher.dart';
import 'transaction_edit_service.dart';
import 'transaction_figures.dart';
import 'transaction_label_fields.dart';
import 'transaction_merchant_field.dart';
import 'unsaved_edits_guard.dart';

/// Lets the user give all [transactions] the same date, merchant or notes.
/// Completes with true when the server took it.
Future<bool> editFieldsOfTransactions(
  BuildContext context,
  List<OfflineTransaction> transactions, {
  TransactionEditService? service,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final strings = BulkEditStrings.of(context);
  int? updatedCount;
  await showFormSheet<void>(
    context,
    useSafeArea: true,
    builder: (_) => _BulkFieldsSheet(
      transactions: transactions,
      service: service ?? TransactionEditService(),
      onSaved: (count) => updatedCount = count,
    ),
  );

  final updated = updatedCount;
  if (updated == null) return false;
  final outcome = strings.updateResult(
    updated: updated,
    failed: 0,
    skipped: transactions.length - updated,
  );
  messenger.showSnackBar(SnackBar(content: Text(outcome)));
  return true;
}

class _BulkFieldsSheet extends StatefulWidget {
  final List<OfflineTransaction> transactions;
  final TransactionEditService service;
  final ValueChanged<int> onSaved;

  const _BulkFieldsSheet({
    required this.transactions,
    required this.service,
    required this.onSaved,
  });

  @override
  State<_BulkFieldsSheet> createState() => _BulkFieldsSheetState();
}

class _BulkFieldsSheetState extends State<_BulkFieldsSheet> with SavingSheet {
  static const _maxNotesLength = 2000;

  final _labels = ValueNotifier(const TransactionLabels());
  final _notes = TextEditingController();
  DateTime? _date;

  @override
  void dispose() {
    _labels.dispose();
    _notes.dispose();
    super.dispose();
  }

  Map<String, String> get _changes {
    final date = _date;
    final merchant = _labels.value.merchant;
    final notes = _notes.text.trim();
    return {
      if (date != null) 'date': toApiDate(date),
      if (merchant != null) 'merchant_id': merchant.id,
      if (notes.isNotEmpty) 'notes': notes,
    };
  }

  Future<String?> _save() async {
    final strings = BulkEditStrings.of(context);
    final changes = _changes;
    if (changes.isEmpty) return strings.nothingEntered;
    if (context.read<ConnectivityService?>()?.isOffline ?? false) return strings.offline;

    final auth = context.read<AuthProvider>();
    final publisher = TransactionEditPublisher(
      transactionsProvider: context.read<TransactionsProvider>(),
      recalculations: AccountRecalculations.maybeOf(context),
    );
    final beforeById = {
      for (final transaction in widget.transactions)
        if (transaction.id case final id?) id: transaction,
    };
    final accessToken = await auth.getValidAccessToken();
    if (accessToken == null) return strings.signInAgain;

    try {
      final saved = await widget.service.updateMany(
        accessToken: accessToken,
        ids: beforeById.keys.toList(),
        changes: changes,
      );
      await publisher.publishAll(
        accessToken: accessToken,
        edits: [
          for (final transaction in saved.transactions)
            if (beforeById[transaction.id] case final before?) (before: before, saved: transaction),
        ],
      );
      widget.onSaved(saved.updatedCount);
      return null;
    } on ForkApiException catch (e) {
      if (e.mayHaveSucceeded) publisher.syncInBackground(accessToken: accessToken);
      return strings.bulkFailure(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = BulkEditStrings.of(context);
    return UnsavedEditsGuard(
      entries: [_labels, _notes],
      hasUnsavedEdits: () => _changes.isNotEmpty,
      staysOpen: isSaving,
      child: SheetBody(
        title: strings.editCount(widget.transactions.length),
        footer: SheetSaveButton(
          label: AppLocalizations.of(context).commonSave,
          isSaving: isSaving,
          failure: failure,
          onSave: () => closeOnceSaved(_save),
        ),
        children: [
          AbsorbPointer(
            absorbing: isSaving,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: SureSpacing.xl,
              children: [
                RecurringHint(strings.emptyFieldsHint),
                RecurringDateField(
                  label: strings.date,
                  date: _date,
                  emptyText: strings.noChange,
                  onPicked: (date) => setState(() => _date = date),
                  onCleared: () => setState(() => _date = null),
                ),
                TransactionMerchantField(labels: _labels, emptyText: strings.noChange),
                TextField(
                  controller: _notes,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: _maxNotesLength,
                  decoration: InputDecoration(
                    labelText: strings.notes,
                    prefixIcon: const Icon(Icons.notes),
                    counterText: '',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
