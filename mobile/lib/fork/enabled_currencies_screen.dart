import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'account_settings.dart';
import 'api/fork_api_client.dart';
import 'collapsing_page.dart';
import 'list_page_parts.dart';
import 'recurring_form_fields.dart';
import 'setting_choice_sheet.dart';
import 'snack_bars.dart';
import 'strings/account_settings_strings.dart';
import 'unsaved_edits_guard.dart';

/// Chooses the currencies the web's money fields offer.
class EnabledCurrenciesScreen extends StatefulWidget {
  /// Always enabled.
  final String baseCurrency;
  final Set<String> enabled;
  final List<SettingChoice> currencies;

  /// May throw [ForkApiException], which the page shows.
  final Future<void> Function(List<String> codes) onSave;

  const EnabledCurrenciesScreen({
    super.key,
    required this.baseCurrency,
    required this.enabled,
    required this.currencies,
    required this.onSave,
  });

  @override
  State<EnabledCurrenciesScreen> createState() => _EnabledCurrenciesScreenState();
}

class _EnabledCurrenciesScreenState extends State<EnabledCurrenciesScreen> {
  late Set<String> _selected = widget.enabled;
  late final List<SettingChoice> _currencies = [
    ...widget.currencies.where((currency) => currency.value == widget.baseCurrency),
    ...widget.currencies.where((currency) => currency.value != widget.baseCurrency),
  ];
  String _query = '';
  bool _isSaving = false;
  String? _error;

  bool get _hasUnsavedEdits => !_isSaving && !setEquals(_selected, widget.enabled);

  void _select(Set<String> selected) => setState(() => _selected = selected);

  void _toggle(String code) =>
      _select(_selected.contains(code) ? _selected.difference({code}) : {..._selected, code});

  Future<void> _save() async {
    final strings = AccountSettingsStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    bool isOpen() => mounted && (route?.isCurrent ?? false);

    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.onSave(_selected.toList());
      if (isOpen()) navigator.pop();
    } on ForkApiException catch (e) {
      if (isOpen()) {
        setState(() => _error = strings.failure(e));
      } else {
        messenger.showError(strings.failure(e));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AccountSettingsStrings.of(context);
    final visible = searchChoices(_currencies, _query);
    final allCodes = {for (final currency in _currencies) currency.value};

    return UnsavedEditsGuard(
      hasUnsavedEdits: () => _hasUnsavedEdits,
      child: CollapsingPage(
        title: strings.currencies,
        bottomBar: RecurringSaveBar(error: _error, isSaving: _isSaving, onSave: _save),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl),
                  child: Text(strings.currenciesHint),
                ),
                ListSearchField(
                  hint: strings.search,
                  onChanged: (query) => setState(() => _query = query),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: SureSpacing.md),
                  child: OverflowBar(
                    children: [
                      TextButton(
                        onPressed: _isSaving ? null : () => _select(allCodes),
                        child: Text(strings.selectAll),
                      ),
                      TextButton(
                        onPressed: _isSaving ? null : () => _select({widget.baseCurrency}),
                        child: Text(strings.baseCurrencyOnly),
                      ),
                    ],
                  ),
                ),
                if (visible.isEmpty) PageMessage(icon: Icons.search_off, title: strings.nothingFound),
              ],
            ),
          ),
          RowSection.builder(
            rowCount: visible.length,
            rowBuilder: (_, index) => _buildRow(strings, visible[index]),
          ),
          const PageEndGap(),
        ],
      ),
    );
  }

  Widget _buildRow(AccountSettingsStrings strings, SettingChoice currency) {
    final isBase = currency.value == widget.baseCurrency;
    return CheckboxListTile(
      title: Text(currency.value),
      subtitle: Text(isBase ? '${currency.label} · ${strings.baseCurrency}' : currency.label),
      value: isBase || _selected.contains(currency.value),
      onChanged: isBase || _isSaving ? null : (_) => _toggle(currency.value),
    );
  }
}
