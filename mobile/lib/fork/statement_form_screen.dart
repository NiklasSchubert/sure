import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../theme/sure_spacing.dart';
import 'account_entry_form.dart';
import 'account_statement.dart';
import 'decimal_text.dart';
import 'form_page.dart';
import 'minor_units.dart';
import 'recurring_form_fields.dart';
import 'strings/statement_form_strings.dart';
import 'unsaved_edits_guard.dart';

/// Edits what Sure read from the file of a statement.
class StatementFormScreen extends StatefulWidget {
  final AccountStatement statement;
  final AccountStatementService service;

  /// The callbacks also run after the user left.
  final void Function(String accessToken, AccountStatement changed) onSaved;
  final void Function(String accessToken) onUncertain;

  const StatementFormScreen({
    super.key,
    required this.statement,
    required this.service,
    required this.onSaved,
    required this.onUncertain,
  });

  @override
  State<StatementFormScreen> createState() => _StatementFormScreenState();
}

class _StatementFormScreenState extends State<StatementFormScreen> with AccountEntryForm {
  // What the server takes
  static const _maxNameLength = 200;
  static const _accountDigits = 4;

  final _formKey = GlobalKey<FormState>();
  late final _statement = widget.statement;
  late final _institution = TextEditingController(text: _statement.institutionName);
  late final _accountName = TextEditingController(text: _statement.accountName);
  late final _accountLast4 = TextEditingController(text: _statement.accountLast4);
  late final _openingBalance = TextEditingController(text: _input(_statement.openingBalance));
  late final _closingBalance = TextEditingController(text: _input(_statement.closingBalance));
  late String? _currency = _statement.currency;
  late DateTime? _periodStart = _statement.periodStart;
  late DateTime? _periodEnd = _statement.periodEnd;

  static String _input(String? decimal) => decimal == null ? '' : decimalInput(decimal);

  bool get _isPeriodReversed {
    final start = _periodStart;
    final end = _periodEnd;
    return start != null && end != null && end.isBefore(start);
  }

  /// What the user changed, by [StatementDetail].
  Map<String, String?> get _changes {
    final texts = {
      StatementDetail.institutionName: (_institution, _statement.institutionName),
      StatementDetail.accountName: (_accountName, _statement.accountName),
      StatementDetail.accountLast4: (_accountLast4, _statement.accountLast4),
    };
    final balances = {
      StatementDetail.openingBalance: (_openingBalance, _statement.openingBalance),
      StatementDetail.closingBalance: (_closingBalance, _statement.closingBalance),
    };
    final dates = {
      StatementDetail.periodStart: (_periodStart, _statement.periodStart),
      StatementDetail.periodEnd: (_periodEnd, _statement.periodEnd),
    };
    return {
      for (final MapEntry(key: detail, value: (field, before)) in texts.entries)
        if (field.text.trim() != (before ?? '')) detail: _presence(field.text.trim()),
      for (final MapEntry(key: detail, value: (field, before)) in balances.entries)
        if (field.text.trim() != _input(before)) detail: parseDecimalInput(field.text),
      for (final MapEntry(key: detail, value: (date, before)) in dates.entries)
        if (!DateUtils.isSameDay(date, before)) detail: date == null ? null : _isoDate(date),
      if (_currency != _statement.currency) StatementDetail.currency: _currency,
    };
  }

  static String? _presence(String text) => text.isEmpty ? null : text;

  static String _isoDate(DateTime date) => DateFormat('yyyy-MM-dd', 'en').format(date);

  @override
  void dispose() {
    for (final field in _textFields) {
      field.dispose();
    }
    super.dispose();
  }

  List<TextEditingController> get _textFields =>
      [_institution, _accountName, _accountLast4, _openingBalance, _closingBalance];

  String? _balanceProblem(String? text, String? before, StatementFormStrings strings) {
    final typed = (text ?? '').trim();
    final isUntouched = typed == _input(before);
    if (isUntouched || typed.isEmpty) return null;
    return decimalProblem(
      typed,
      strings,
      decimals: storedDecimalsOf(_currency ?? ''),
      digits: maxStoredWholeDigits,
      mayBeNegative: true,
    );
  }

  Future<void> _save() async {
    if (isBusy || !validateInView(_formKey) || _isPeriodReversed) return;
    final changes = _changes;
    if (changes.isEmpty) return Navigator.of(context).pop();

    final strings = StatementFormStrings.of(context);
    await submit(
      strings,
      action: EntryAction.save,
      onUncertain: widget.onUncertain,
      (accessToken) async {
        final changed = await widget.service.update(
          accessToken: accessToken,
          id: _statement.id,
          changes: changes,
        );
        widget.onSaved(accessToken, changed);
        return strings.saved;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = StatementFormStrings.of(context);
    return UnsavedEditsGuard(
      entries: _textFields,
      hasUnsavedEdits: () => !isBusy && _changes.isNotEmpty,
      child: Form(
        key: _formKey,
        child: FormPage(
          title: strings.title,
          isLocked: isBusy,
          saveBar: EntrySaveBar(form: this, onSave: _save),
          children: [
            Text(strings.explanation),
            const SizedBox(height: SureSpacing.xl),
            ..._periodFields(strings),
            ..._balanceFields(strings),
            ..._accountFields(strings),
          ],
        ),
      ),
    );
  }

  List<Widget> _periodFields(StatementFormStrings strings) => [
        RecurringDateField(
          label: strings.periodStart,
          date: _periodStart,
          onPicked: (date) => setState(() => _periodStart = date),
          onCleared: () => setState(() => _periodStart = null),
        ),
        const SizedBox(height: SureSpacing.xl),
        RecurringDateField(
          label: strings.periodEnd,
          date: _periodEnd,
          onPicked: (date) => setState(() => _periodEnd = date),
          onCleared: () => setState(() => _periodEnd = null),
        ),
        if (_isPeriodReversed)
          Semantics(
            liveRegion: true,
            child: Text(
              strings.periodReversed,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: SureSpacing.xl),
      ];

  List<Widget> _balanceFields(StatementFormStrings strings) {
    final currencies = {if (_statement.currency case final currency?) currency, ...recurringCurrencies};
    return [
      DecimalField(
        controller: _openingBalance,
        label: strings.openingBalance,
        suffix: _currency,
        mayBeNegative: true,
        validator: (text) => _balanceProblem(text, _statement.openingBalance, strings),
      ),
      DecimalField(
        controller: _closingBalance,
        label: strings.closingBalance,
        suffix: _currency,
        mayBeNegative: true,
        validator: (text) => _balanceProblem(text, _statement.closingBalance, strings),
      ),
      RecurringSelect<String?>(
        label: strings.currency,
        selected: _currency,
        options: {for (final currency in currencies) currency: currency},
        onSelected: (currency) => setState(() => _currency = currency),
      ),
      const SizedBox(height: SureSpacing.xl),
    ];
  }

  List<Widget> _accountFields(StatementFormStrings strings) => [
        TextFormField(
          controller: _institution,
          inputFormatters: [LengthLimitingTextInputFormatter(_maxNameLength)],
          decoration: InputDecoration(labelText: strings.institution),
        ),
        const SizedBox(height: SureSpacing.xl),
        TextFormField(
          controller: _accountName,
          inputFormatters: [LengthLimitingTextInputFormatter(_maxNameLength)],
          decoration: InputDecoration(labelText: strings.accountName),
        ),
        const SizedBox(height: SureSpacing.xl),
        TextFormField(
          controller: _accountLast4,
          inputFormatters: [LengthLimitingTextInputFormatter(_accountDigits)],
          decoration: InputDecoration(labelText: strings.accountLast4),
        ),
      ];
}
