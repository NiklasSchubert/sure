import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../utils/amount_parser.dart';
import 'device_locale.dart';
import 'form_sheet.dart';
import 'minor_units.dart';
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

/// Asks for the amount of one due date. Completes with a plain decimal in
/// major units, or null when dismissed. Null [initialCents] leaves the field
/// empty.
Future<String?> showBillAmountSheet(
  BuildContext context, {
  required String currency,
  required int centsPerUnit,
  required int? initialCents,
}) {
  return showFormSheet<String>(
    context,
    builder: (_) => _BillAmountSheet(
      currency: currency,
      centsPerUnit: centsPerUnit,
      initialCents: initialCents,
    ),
  );
}

class _BillAmountSheet extends StatefulWidget {
  final String currency;
  final int centsPerUnit;
  final int? initialCents;

  const _BillAmountSheet({
    required this.currency,
    required this.centsPerUnit,
    required this.initialCents,
  });

  @override
  State<_BillAmountSheet> createState() => _BillAmountSheetState();
}

class _BillAmountSheetState extends State<_BillAmountSheet> {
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
    Navigator.of(context).pop(amount.canonicalValue);
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: [_controller],
      hasUnsavedEdits: () => _controller.text.trim() != _initialText(),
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
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              autofocus: true,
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
            const SizedBox(height: 12),
            FilledButton(onPressed: _save, child: Text(AppLocalizations.of(context).commonSave)),
          ],
        ),
      ),
    );
  }
}
