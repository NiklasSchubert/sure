import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/privacy_provider.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'account_entries_view.dart';
import 'account_entry_form.dart';
import 'account_recalculation.dart';
import 'account_valuation.dart';
import 'decimal_text.dart';
import 'device_locale.dart';
import 'minor_units.dart';
import 'strings/valuation_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';
import 'unsaved_edits_guard.dart';

/// Updates an account's balance, or edits an earlier update, [valuation].
class ValuationFormScreen extends StatefulWidget {
  final String accountId;
  final String accountType;
  final String currency;

  /// Null while it is not known.
  final String? currentBalance;
  final AccountValuation? valuation;
  final ValuationService service;
  final AccountRecalculations recalculations;

  /// The callbacks also run after the user left. [onSaved] gets the changed
  /// valuation, or null for a new one.
  final void Function(String accessToken, AccountValuation? changed) onSaved;
  final void Function(String accessToken, String id) onDeleted;
  final void Function(String accessToken) onUncertain;

  const ValuationFormScreen({
    super.key,
    required this.accountId,
    required this.accountType,
    required this.currency,
    required this.currentBalance,
    required this.valuation,
    required this.service,
    required this.recalculations,
    required this.onSaved,
    required this.onDeleted,
    required this.onUncertain,
  });

  @override
  State<ValuationFormScreen> createState() => _ValuationFormScreenState();
}

class _ValuationFormScreenState extends State<ValuationFormScreen> with AccountEntryForm {
  static const _maxWholeDigits = 15;

  final _formKey = GlobalKey<FormState>();
  late final _amountController = TextEditingController(text: _initialAmount());
  late final _notesController = TextEditingController(text: widget.valuation?.notes);
  late DateTime _date = widget.valuation?.date ?? DateUtils.dateOnly(DateTime.now());

  String _initialAmount() {
    final valuation = widget.valuation;
    return valuation == null ? '' : decimalInput(valuation.amount);
  }

  bool get _hasUnsavedEdits {
    if (isBusy) return false;
    final valuation = widget.valuation;
    final changesDate = valuation != null && !DateUtils.isSameDay(_date, valuation.date);
    return changesDate ||
        _amountController.text.trim() != _initialAmount() ||
        _notesController.text.trim() != (valuation?.notes ?? '');
  }

  @override
  void dispose() {
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  bool _changesBalance(AccountValuation valuation, ValuationDraft draft) =>
      !isSameDecimal(valuation.amount, draft.amount) ||
      !DateUtils.isSameDay(valuation.date, draft.date);

  // An amount with more decimals than the currency has may stay as it is
  String? _amountProblem(String? text, ValuationStrings strings) {
    final isUntouched = widget.valuation != null && text == _initialAmount();
    if (isUntouched) return null;
    return decimalProblem(
      text ?? '',
      strings,
      decimals: storedDecimalsOf(widget.currency),
      digits: _maxWholeDigits,
      mayBeNegative: true,
    );
  }

  Future<void> _save() async {
    if (isBusy || _formKey.currentState?.validate() != true) return;
    final amount = parseDecimalInput(_amountController.text);
    if (amount == null) return;

    final strings = ValuationStrings.of(context, widget.accountType);
    final draft = ValuationDraft(date: _date, amount: amount, notes: _notesController.text.trim());
    final valuation = widget.valuation;
    final changesBalance = valuation == null || _changesBalance(valuation, draft);
    if (!changesBalance && valuation.notes == draft.notes) {
      Navigator.of(context).pop();
      return;
    }

    await submit(
      strings,
      onUncertain: widget.onUncertain,
      (accessToken) async {
        if (changesBalance) {
          final isConfirmed = await _confirm(accessToken, draft);
          if (!isConfirmed) return null;
        }
        await widget.recalculations.write(
          accessToken: accessToken,
          accountIds: {widget.accountId},
          request: () => valuation == null
              ? widget.service.create(
                  accessToken: accessToken,
                  accountId: widget.accountId,
                  draft: draft,
                )
              : widget.service.update(
                  accessToken: accessToken,
                  id: valuation.id,
                  draft: draft,
                  changesBalance: changesBalance,
                ),
        );
        widget.onSaved(accessToken, valuation?.changedTo(draft));
        return strings.saved;
      },
    );
  }

  Future<bool> _confirm(String accessToken, ValuationDraft draft) async {
    final preview = await widget.service.preview(
      accessToken: accessToken,
      accountId: widget.accountId,
      draft: draft,
      valuationId: widget.valuation?.id,
    );
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _PreviewDialog(
        preview: preview,
        strings: ValuationStrings.of(context, widget.accountType),
        currency: widget.currency,
        date: draft.date,
        previousDate: widget.valuation?.date ?? draft.date,
      ),
    );
    return confirmed == true;
  }

  Future<void> _delete(AccountValuation valuation) async {
    if (isBusy) return;
    final strings = ValuationStrings.of(context, widget.accountType);
    final amount = MoneyMasker.mask(
      formatDecimalMoney(valuation.amount, valuation.currency),
      hidden: context.read<PrivacyProvider>().hidden,
    );
    final date = DateFormat.yMMMd(deviceLocale).format(valuation.date);
    final confirmed = await confirmEntryDeletion(
      context,
      question: strings.deleteQuestion,
      details: [
        strings.kind(valuation.kind),
        '$date · $amount',
        if (valuation.notes.isNotEmpty) '${strings.notes}: ${valuation.notes}',
        strings.recalculationNotice,
        strings.cannotUndo,
      ],
    );
    if (!confirmed || !mounted) return;

    await submit(
      strings,
      onUncertain: widget.onUncertain,
      (accessToken) async {
        await widget.recalculations.write(
          accessToken: accessToken,
          accountIds: {widget.accountId},
          request: () => widget.service.delete(accessToken: accessToken, id: valuation.id),
        );
        widget.onDeleted(accessToken, valuation.id);
        return strings.deleted;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: [_amountController, _notesController],
      hasUnsavedEdits: () => _hasUnsavedEdits,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final strings = ValuationStrings.of(context, widget.accountType);
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final valuation = widget.valuation;
    final isNew = valuation == null;
    final error = formError;
    final currentBalance = widget.currentBalance;
    final hideAmounts = context.watch<PrivacyProvider>().hidden;

    return Scaffold(
      appBar: AppBar(
        title: SyncStatusTitle(title: isNew ? strings.updateBalance : strings.editUpdate),
      ),
      // Nothing may open on top of the form while it saves
      body: AbsorbPointer(
        absorbing: isBusy,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16).aboveSystemBar(context),
            children: [
              if (isNew) ...[
                if (currentBalance != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(strings.currentBalance),
                    trailing: Text(
                      MoneyMasker.mask(
                        formatDecimalMoney(currentBalance, widget.currency),
                        hidden: hideAmounts,
                      ),
                      style: SureMoney.tabular(theme.textTheme.titleMedium),
                    ),
                  ),
                RecalculationNotice(
                  accountId: widget.accountId,
                  recalculations: widget.recalculations,
                  strings: strings,
                ),
              ],
              DecimalField(
                controller: _amountController,
                label: isNew ? strings.newBalance : strings.balanceOnDate,
                suffix: widget.currency,
                mayBeNegative: true,
                validator: (text) => _amountProblem(text, strings),
              ),
              EntryDateField(
                label: strings.date,
                date: _date,
                lastDate: DateUtils.dateOnly(DateTime.now()),
                onPicked: (date) => setState(() => _date = date),
              ),
              TextFormField(
                controller: _notesController,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(labelText: strings.notes),
              ),
              if (error != null) ...[
                const SizedBox(height: 16),
                Text(error, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 24),
              FilledButton(onPressed: isBusy ? null : _save, child: Text(l.commonSave)),
              if (valuation != null)
                TextButton(
                  onPressed: isBusy ? null : () => _delete(valuation),
                  style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                  child: Text(l.commonDelete),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewDialog extends StatelessWidget {
  final ValuationPreview preview;
  final ValuationStrings strings;
  final String currency;
  final DateTime date;

  /// The day of the old balance: that of the entry before it is moved.
  final DateTime previousDate;

  const _PreviewDialog({
    required this.preview,
    required this.strings,
    required this.currency,
    required this.date,
    required this.previousDate,
  });

  @override
  Widget build(BuildContext context) {
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final replaced = preview.replaced;
    final formatDate = DateFormat.yMMMd(deviceLocale).format;
    final amountsByLabel = {
      strings.balanceSoFar(formatDate(previousDate)): preview.oldBalance,
      strings.balanceWillBe(formatDate(date)): preview.newBalance,
      strings.holdingsValue: preview.holdingsValue,
      strings.brokerageCash: preview.cashBalance,
    };

    String money(String amount) =>
        MoneyMasker.mask(formatDecimalMoney(amount, currency), hidden: hideAmounts);

    return AlertDialog(
      title: Text(strings.confirmTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final MapEntry(key: label, value: amount) in amountsByLabel.entries)
              if (amount != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(child: Text(label)),
                      const SizedBox(width: 16),
                      Text(money(amount), style: SureMoney.tabular(null)),
                    ],
                  ),
                ),
            if (replaced != null) ...[
              Text(
                strings.replaces(replaced.kind, money(replaced.amount)),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 8),
            ],
            Text(strings.recalculationNotice),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(AppLocalizations.of(context).commonCancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(strings.updateBalance),
        ),
      ],
    );
  }
}
