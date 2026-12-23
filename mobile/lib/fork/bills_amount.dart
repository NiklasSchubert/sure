import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../utils/amount_parser.dart';
import 'device_locale.dart';
import 'form_sheet.dart';
import 'minor_units.dart';
import 'saving_sheet.dart';
import 'strings/bills_strings.dart';
import 'unsaved_edits_guard.dart';

/// [cents] as the user would type them.
String billAmountInput(int cents, {required int centsPerUnit}) {
  return NumberFormat.decimalPatternDigits(
    locale: deviceLocale,
    decimalDigits: decimalsForMinorUnits(centsPerUnit),
  ).format(cents / centsPerUnit);
}

/// Null when [text] is not a number.
ParsedAmount? parseBillAmount(String text) {
  try {
    return AmountParser.parse(text, locale: deviceLocale);
  } on FormatException {
    return null;
  }
}

/// Asks for the amount of one due date. Stays open until [save] has saved it, a
/// plain decimal in major units, and with the reason when it completes with
/// one. Null [initialCents] leaves the field empty.
Future<void> showBillAmountSheet(
  BuildContext context, {
  required String currency,
  required int centsPerUnit,
  required int? initialCents,
  required Future<String?> Function(String amount) save,
}) {
  return showFormSheet<void>(
    context,
    builder: (_) => _BillAmountSheet(
      currency: currency,
      centsPerUnit: centsPerUnit,
      initialCents: initialCents,
      save: save,
    ),
  );
}

class _BillAmountSheet extends StatefulWidget {
  final String currency;
  final int centsPerUnit;
  final int? initialCents;
  final Future<String?> Function(String amount) save;

  const _BillAmountSheet({
    required this.currency,
    required this.centsPerUnit,
    required this.initialCents,
    required this.save,
  });

  @override
  State<_BillAmountSheet> createState() => _BillAmountSheetState();
}

class _BillAmountSheetState extends State<_BillAmountSheet> with SavingSheet {
  late final TextEditingController _controller = TextEditingController(text: _initialText());
  bool _showError = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _initialText() {
    final cents = widget.initialCents;
    return cents == null ? '' : billAmountInput(cents, centsPerUnit: widget.centsPerUnit);
  }

  void _save() {
    final amount = parseBillAmount(_controller.text);
    if (amount == null || amount.value < 0) {
      setState(() => _showError = true);
      return;
    }
    closeOnceSaved(() => widget.save(amount.canonicalValue));
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: [_controller],
      hasUnsavedEdits: () => _controller.text.trim() != _initialText(),
      staysOpen: isSaving,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final strings = BillsStrings.of(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + keyboardInset),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strings.changeAmount, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              autofocus: true,
              enabled: !isSaving,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: '${strings.amount} (${widget.currency})',
                helperText: strings.changeAmountHint,
                errorText: _showError ? strings.amountNotValid : null,
              ),
              onChanged: (_) {
                if (_showError) setState(() => _showError = false);
              },
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 16),
            SheetSaveButton(
              label: AppLocalizations.of(context).commonSave,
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
