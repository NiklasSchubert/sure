import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../utils/amount_parser.dart';
import 'fork_strings.dart';

class BudgetAmountField {
  final String label;

  /// In minor units; null when nothing is budgeted yet.
  final int? initialCents;

  const BudgetAmountField({required this.label, required this.initialCents});
}

/// Asks for one amount per field, in major units. Completes with null when
/// dismissed; otherwise every amount is a number of at least 0.
Future<List<double>?> showBudgetAmountSheet(
  BuildContext context, {
  required String title,
  required List<BudgetAmountField> fields,
}) {
  return showModalBottomSheet<List<double>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _BudgetAmountSheet(
      title: title,
      fields: fields,
      locale: Localizations.localeOf(context).toString(),
    ),
  );
}

class _BudgetAmountSheet extends StatefulWidget {
  final String title;
  final List<BudgetAmountField> fields;
  final String locale;

  const _BudgetAmountSheet({required this.title, required this.fields, required this.locale});

  @override
  State<_BudgetAmountSheet> createState() => _BudgetAmountSheetState();
}

class _BudgetAmountSheetState extends State<_BudgetAmountSheet> {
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

  String _initialText(int? cents) {
    if (cents == null) return '';
    return NumberFormat.decimalPatternDigits(locale: widget.locale, decimalDigits: 2).format(cents / 100);
  }

  double? _parse(String text) {
    if (text.trim().isEmpty) return 0;
    try {
      final parsed = AmountParser.parse(text, locale: widget.locale).value;
      return parsed >= 0 ? parsed : null;
    } on FormatException {
      return null;
    }
  }

  void _save() {
    final amounts = [for (final controller in _controllers) _parse(controller.text)];
    final valid = amounts.whereType<double>().toList();
    if (valid.length != amounts.length) {
      setState(() => _showErrors = true);
      return;
    }
    Navigator.of(context).pop(valid);
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + keyboardInset),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            for (final (index, field) in widget.fields.indexed) ...[
              TextField(
                controller: _controllers[index],
                autofocus: index == 0,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: field.label,
                  errorText: _showErrors && _parse(_controllers[index].text) == null
                      ? ForkStrings.amountNotValid
                      : null,
                ),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 12),
            ],
            FilledButton(onPressed: _save, child: const Text(ForkStrings.save)),
          ],
        ),
      ),
    );
  }
}
