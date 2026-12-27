import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../utils/money_masker.dart';
import 'api/fork_api_client.dart';
import 'chip_row.dart';
import 'decimal_text.dart';
import 'form_sheet.dart';
import 'import_export_widgets.dart';
import 'import_paged_rows.dart';
import 'import_setup.dart';
import 'import_setup_page.dart';
import 'import_setup_steps.dart';
import 'paged_entries.dart';
import 'saving_sheet.dart';
import 'sheet_body.dart';
import 'strings/import_setup_strings.dart';
import 'unsaved_edits_guard.dart';

/// The rows as they were read, to correct them or leave them out.
class ImportRowsPage extends StatefulWidget {
  final ImportSetup setup;
  final ImportSetupService service;
  final SetupNavigation navigation;

  /// Brings the counts of [setup] up to date.
  final Future<void> Function() onChanged;

  const ImportRowsPage({
    super.key,
    required this.setup,
    required this.service,
    required this.navigation,
    required this.onChanged,
  });

  @override
  State<ImportRowsPage> createState() => _ImportRowsPageState();
}

class _ImportRowsPageState extends State<ImportRowsPage> with ServerScreen {
  late bool _showsOnlyInvalid = widget.setup.invalidRowsCount > 0;
  late PagedEntries<ImportRow, void> _rows = _createList();

  PagedEntries<ImportRow, void> _createList() {
    final onlyInvalid = _showsOnlyInvalid;
    return PagedEntries(
      loadPage: (token, page) => widget.service.fetchRows(
        accessToken: token,
        id: widget.setup.id,
        page: page,
        onlyInvalid: onlyInvalid,
      ),
      idOf: (row) => row.id,
    )..addListener(_onLoaded);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    _rows.dispose();
    super.dispose();
  }

  void _onLoaded() => setState(() {});

  Future<void> _reload() async {
    final token = await accessToken();
    if (!mounted) return;
    token == null ? _rows.fail(const ForkApiException(401)) : await _rows.reload(token);
  }

  Future<void> _loadMore() async {
    final token = await accessToken();
    if (token != null && mounted) await _rows.loadMore(token);
  }

  void _show({required bool onlyInvalid}) {
    if (onlyInvalid == _showsOnlyInvalid) return;
    final previous = _rows;
    setState(() {
      _showsOnlyInvalid = onlyInvalid;
      _rows = _createList();
    });
    previous.dispose();
    unawaited(_reload());
  }

  Future<void> _open(ImportRow row) async {
    var hasChanged = false;
    await showFormSheet<void>(
      context,
      useSafeArea: true,
      builder: (_) => _RowSheet(
        row: row,
        setup: widget.setup,
        service: widget.service,
        onChanged: () => hasChanged = true,
      ),
    );
    if (!hasChanged || !mounted) return;
    // The pages shift when a row leaves the list
    await Future.wait([widget.onChanged(), _reload()]);
  }

  @override
  Widget build(BuildContext context) {
    final strings = ImportSetupStrings.of(context);
    final setup = widget.setup;
    final hasInvalid = setup.invalidRowsCount > 0;
    return ImportSetupPage(
      navigation: widget.navigation,
      question: strings.rowsTitle,
      explanation: hasInvalid
          ? strings.invalidRows(setup.invalidRowsCount)
          : strings.rowsRead(setup.rowsCount),
      onRefresh: _reload,
      slivers: [
        SliverToBoxAdapter(
          child: ChipRow(
            padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl),
            chips: [
              RowChip(
                id: 'invalid',
                label: '${strings.withProblems} (${setup.invalidRowsCount})',
                isSelected: _showsOnlyInvalid,
                onSelected: (_) => _show(onlyInvalid: true),
              ),
              RowChip(
                id: 'all',
                label: '${strings.allRows} (${setup.rowsCount})',
                isSelected: !_showsOnlyInvalid,
                onSelected: (_) => _show(onlyInvalid: false),
              ),
            ],
          ),
        ),
        ...pagedSlivers(
          context,
          list: _rows,
          strings: strings,
          emptyText: _showsOnlyInvalid ? strings.noProblems : strings.noRows,
          onReload: _reload,
          onMore: _loadMore,
          rowBuilder: (row) => _buildRow(row, strings),
        ),
      ],
    );
  }

  static String? _problemOf(ImportRow row, ImportKind kind, ImportSetupStrings strings) {
    if (row.isValid) return null;
    if (row.hasExtraValues) return strings.extraValues;
    return strings.problemWith(
      row.invalidFields.map((field) => strings.fieldName(kind, field)).join(', '),
    );
  }

  Widget _buildRow(ImportRow row, ImportSetupStrings strings) {
    final kind = widget.setup.kind;
    final hidesAmounts = context.watch<PrivacyProvider>().hidden;
    final shownValues = [
      for (final field in widget.setup.rowFields)
        if (row.values[field.name] case final value? when value.isNotEmpty)
          MoneyMasker.mask(
            _shownValue(field.name, value),
            hidden: hidesAmounts && _numberFields.contains(field.name),
          ),
    ];
    final problem = _problemOf(row, kind, strings);
    return ListTile(
      title: Text(shownValues.isEmpty ? strings.emptyValue : shownValues.join(' · ')),
      subtitle: Text(
        [strings.rowNumber(row.number), if (problem != null) problem].join(' · '),
        style: problem == null
            ? null
            : TextStyle(color: SureColors.of(context).palette.destructive),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _open(row),
    );
  }
}

const _numberFields = {'amount', 'qty', 'price'};
final _plainDecimal = RegExp(r'^-?\d+(\.\d+)?$');

/// The server writes numbers as plain decimals. What it could not read as one
/// stays as it is.
String _shownValue(String field, String value) {
  final isNumber = _numberFields.contains(field) && _plainDecimal.hasMatch(value);
  return isNumber ? decimalInput(value) : value;
}

/// Corrects a row or leaves it out.
class _RowSheet extends StatefulWidget {
  final ImportRow row;
  final ImportSetup setup;
  final ImportSetupService service;

  /// The server may have changed the row.
  final VoidCallback onChanged;

  const _RowSheet({
    required this.row,
    required this.setup,
    required this.service,
    required this.onChanged,
  });

  @override
  State<_RowSheet> createState() => _RowSheetState();
}

class _RowSheetState extends State<_RowSheet> with ServerScreen {
  late ImportRow _row = widget.row;
  late final _fields = {
    for (final field in widget.setup.rowFields)
      if (field.isEditable) field.name: TextEditingController(text: _shown(field.name)),
  };
  bool _isBusy = false;
  String? _failure;

  /// Fields with a text that is no number.
  Set<String> _unreadable = const {};

  String _shown(String field) => _shownValue(field, _row.values[field] ?? '');

  /// The new texts by field.
  Map<String, String> get _edits => {
        for (final MapEntry(key: name, value: field) in _fields.entries)
          if (field.text != _shown(name)) name: field.text,
      };

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  /// Closes the sheet when [request] completes with true.
  Future<void> _run(Future<bool> Function(String token) request) async {
    if (_isBusy) return;
    final strings = ImportSetupStrings.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _isBusy = true;
      _failure = null;
    });
    try {
      final token = await accessToken();
      if (token == null) return;
      final isDone = await request(token);
      widget.onChanged();
      if (isDone && isOnTop) navigator.pop();
    } on ForkApiException catch (e) {
      if (e.mayHaveSucceeded) widget.onChanged();
      if (mounted) {
        setState(() => _failure = e.mayHaveSucceeded ? strings.noAnswer : strings.failure(e));
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _save() async {
    final edits = _edits;
    if (edits.isEmpty) return Navigator.pop(context);

    final numbers = {
      for (final MapEntry(key: name, value: text) in edits.entries)
        if (_numberFields.contains(name) && text.trim().isNotEmpty) name: parseDecimalInput(text),
    };
    final unreadable = numbers.keys.where((name) => numbers[name] == null).toSet();
    setState(() => _unreadable = unreadable);
    if (unreadable.isNotEmpty) return;

    final strings = ImportSetupStrings.of(context);
    await _run((token) async {
      final changed = await widget.service.changeRow(
        accessToken: token,
        id: widget.setup.id,
        rowId: _row.id,
        values: {
          for (final MapEntry(key: name, value: text) in edits.entries)
            name: numbers[name] ?? text.trim(),
        },
      );
      if (!mounted) return false;
      setState(() {
        _row = changed;
        _failure = changed.isValid ? null : strings.stillInvalid;
      });
      return changed.isValid;
    });
  }

  Future<void> _leaveOut() async {
    final strings = ImportSetupStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.leaveOutQuestion(_row.number),
      explanation: strings.leaveOutExplanation,
      action: strings.leaveOut,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await _run((token) async {
      await widget.service.leaveRowOut(
        accessToken: token,
        id: widget.setup.id,
        rowId: _row.id,
      );
      return true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = ImportSetupStrings.of(context);
    final kind = widget.setup.kind;
    return UnsavedEditsGuard(
      entries: _fields.values.toList(),
      hasUnsavedEdits: () => _edits.isNotEmpty,
      staysOpen: _isBusy,
      child: SheetBody(
        title: strings.rowNumber(_row.number),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetSaveButton(
              label: AppLocalizations.of(context).commonSave,
              isSaving: _isBusy,
              failure: _failure,
              onSave: _save,
            ),
            TextButton(
              onPressed: _isBusy ? null : _leaveOut,
              child: Text(strings.leaveOut),
            ),
          ],
        ),
        children: [
          if (_row.hasExtraValues) Text(strings.extraValuesExplanation),
          for (final field in widget.setup.rowFields)
            Padding(
              padding: const EdgeInsets.only(top: SureSpacing.lg),
              child: _buildField(field, strings.fieldName(kind, field.name), strings),
            ),
        ],
      ),
    );
  }

  Widget _buildField(ImportRowField field, String label, ImportSetupStrings strings) {
    final isInvalid = _row.invalidFields.contains(field.name);
    final isUnreadable = _unreadable.contains(field.name);
    final decoration = InputDecoration(
      labelText: label,
      errorText: isUnreadable || isInvalid
          ? _problem(field.name, label, strings, isUnreadable: isUnreadable)
          : null,
    );
    final controller = _fields[field.name];
    if (controller != null) {
      return TextField(controller: controller, enabled: !_isBusy, decoration: decoration);
    }
    return InputDecorator(
      decoration: decoration,
      child: Text(_row.values[field.name] ?? ''),
    );
  }

  String _problem(
    String field,
    String label,
    ImportSetupStrings strings, {
    required bool isUnreadable,
  }) {
    if (isUnreadable) return strings.enterNumber;
    final format = widget.setup.choices[ImportChoice.dateFormat];
    final formatLabel =
        widget.setup.dateFormats.where((known) => known.format == format).firstOrNull?.label;
    final isDate = field == 'date' && formatLabel != null;
    return isDate ? strings.enterDate(formatLabel) : strings.problemWith(label);
  }
}
