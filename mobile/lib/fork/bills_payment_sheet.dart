import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'bills_amount.dart';
import 'bills_occurrence.dart';
import 'device_locale.dart';
import 'form_sheet.dart';
import 'recurring_form_fields.dart';
import 'saving_sheet.dart';
import 'strings/bills_strings.dart';
import 'unsaved_edits_guard.dart';

/// [amount] is a plain decimal in major units.
typedef ManualPayment = ({String amount, DateTime paidOn});

/// Asks for a payment that has no transaction. Stays open until [save] has saved
/// it, and with the reason when it completes with one. With [hideAmounts] the
/// open amount is not filled in.
Future<void> showManualPaymentSheet(
  BuildContext context, {
  required BillOccurrence bill,
  required DateTime now,
  required bool hideAmounts,
  required Future<String?> Function(ManualPayment payment) save,
}) {
  return showFormSheet<void>(
    context,
    builder: (_) =>
        _ManualPaymentSheet(bill: bill, now: now, hideAmounts: hideAmounts, save: save),
  );
}

class _ManualPaymentSheet extends StatefulWidget {
  final BillOccurrence bill;
  final DateTime now;
  final bool hideAmounts;
  final Future<String?> Function(ManualPayment payment) save;

  const _ManualPaymentSheet({
    required this.bill,
    required this.now,
    required this.hideAmounts,
    required this.save,
  });

  @override
  State<_ManualPaymentSheet> createState() => _ManualPaymentSheetState();
}

class _ManualPaymentSheetState extends State<_ManualPaymentSheet> with SavingSheet {
  static const _yearsBack = 5;

  late final TextEditingController _controller = TextEditingController(text: _initialText());
  late DateTime _paidOn = _today;
  bool _showError = false;

  DateTime get _today => DateUtils.dateOnly(widget.now);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _initialText() {
    final bill = widget.bill;
    final isKnown = !widget.hideAmounts && bill.remainingCents > 0;
    return isKnown ? billAmountInput(bill.remainingCents, centsPerUnit: bill.centsPerUnit) : '';
  }

  bool get _hasUnsavedEdits =>
      _controller.text.trim() != _initialText() || !DateUtils.isSameDay(_paidOn, _today);

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _paidOn,
      firstDate: DateTime(_today.year - _yearsBack),
      lastDate: _today,
    );
    if (picked != null && mounted) setState(() => _paidOn = picked);
  }

  void _save() {
    final amount = parseBillAmount(_controller.text);
    if (amount == null || amount.value <= 0) {
      setState(() => _showError = true);
      return;
    }
    closeOnceSaved(() => widget.save((amount: amount.canonicalValue, paidOn: _paidOn)));
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: [_controller],
      hasUnsavedEdits: () => _hasUnsavedEdits,
      staysOpen: isSaving,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final strings = BillsStrings.of(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + keyboardInset),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strings.recordPayment, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              autofocus: true,
              enabled: !isSaving,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: '${strings.amount} (${widget.bill.currency})',
                helperText: strings.recordPaymentHint,
                errorText: _showError ? strings.amountNotAboveZero : null,
              ),
              onChanged: (_) {
                if (_showError) setState(() => _showError = false);
              },
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 16),
            RecurringTapField(
              label: strings.date,
              text: DateFormat.yMMMEd(deviceLocale).format(_paidOn),
              icon: Icons.calendar_today,
              onTap: isSaving ? null : _pickDate,
            ),
            const SizedBox(height: 16),
            SheetSaveButton(
              label: strings.recordPayment,
              isSaving: isSaving,
              failure: failure,
              onSave: _save,
            ),
          ],
        ),
      ),
    );
  }
}
