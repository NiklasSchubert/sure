import 'dart:async';

import 'package:flutter/material.dart';

import 'account_settings.dart';
import 'account_settings_page.dart';
import 'account_settings_store.dart';
import 'bank_sync_scope.dart';
import 'enabled_currencies_screen.dart';
import 'household_members_screen.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'setting_text_form.dart';
import 'strings/account_settings_strings.dart';
import 'strings/household_members_strings.dart';

/// Shows what the signed-in user may change, and leaves out the rest like the web.
class HouseholdSettingsScreen extends StatefulWidget {
  final AccountSettingsStore? store;

  const HouseholdSettingsScreen({super.key, this.store});

  @override
  State<HouseholdSettingsScreen> createState() => _HouseholdSettingsScreenState();
}

class _HouseholdSettingsScreenState extends State<HouseholdSettingsScreen>
    with ServerScreen, AccountSettingsPage {
  // Of Family#month_start_day, so that every month has it
  static const _lastMonthStartDay = 28;

  @override
  late final AccountSettingsStore store = widget.store ?? AccountSettingsStore.instance;

  void _editName(HouseholdSettings household, String title) {
    unawaited(openTexts(
      title: title,
      field: 'name',
      texts: [SettingText(label: title, initial: household.name)],
      request: (token, entered) => store.updateHousehold(token, {'name': entered.single}),
    ));
  }

  void _chooseCurrencies(HouseholdSettings household, SettingChoices choices) {
    unawaited(Navigator.of(context).push(
      BankSyncScope.route<void>(
        context,
        (_) => EnabledCurrenciesScreen(
          baseCurrency: household.currency,
          enabled: household.enabledCurrencies,
          currencies: choices.currencies,
          onSave: (codes) => send(
            'enabled_currencies',
            (token) => store.updateHousehold(token, {'enabled_currencies': codes}),
          ),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AccountSettingsStrings.of(context);
    return buildPage(
      context,
      title: strings.household,
      sections: (_, household, choices) => [
        RowSection(rows: _generalRows(strings, household, choices)),
        RowSection(title: strings.budget, rows: _budgetRows(strings, household)),
        if (store.canShareBudget) _buildBudgetSharing(strings),
        RowSection(
          title: strings.accountsAndTransactions,
          rows: [
            if (household.canChange('default_account_sharing')) _sharingRow(strings, household),
            _switch(household, 'auto_generate_transaction_names', strings.autoNames,
                strings.autoNamesHint),
            _switch(household, 'manual_reconciliation', strings.manualReconciliation,
                strings.manualReconciliationHint),
          ].nonNulls.toList(),
        ),
      ],
    );
  }

  Widget _buildBudgetSharing(AccountSettingsStrings strings) {
    final shares = store.budgetShares;
    if (shares == null) {
      return SliverToBoxAdapter(
        child: PageNotice(
          icon: Icons.error_outline,
          text: strings.budgetSharingFailed,
          onRetry: reload,
        ),
      );
    }
    return RowSection(
      title: strings.budgetSharing,
      rows: [
        for (final share in shares) _shareRow(strings, share),
        if (shares.isEmpty) ListTile(title: Text(strings.budgetSharingNoMembers)),
      ],
    );
  }

  List<Widget> _generalRows(
    AccountSettingsStrings strings,
    HouseholdSettings household,
    SettingChoices choices,
  ) {
    final nameTitle = household.isGroup ? strings.groupName : strings.householdName;
    final additional = household.enabledCurrencies.length - 1;
    return [
      settingRow(
        title: nameTitle,
        shown: household.name ?? strings.notSet,
        onTap: household.canChange('name') ? () => _editName(household, nameTitle) : null,
      ),
      settingRow(
        title: HouseholdMembersStrings.of(context).title,
        shown: HouseholdMembersStrings.of(context).entryHint,
        onTap: () => Navigator.of(context).push(
          BankSyncScope.route<void>(context, (_) => const HouseholdMembersScreen()),
        ),
      ),
      settingRow(
        title: strings.baseCurrency,
        shown: '${_labelOf(choices.currencies, household.currency)}\n${strings.baseCurrencyHint}',
        onTap: null,
      ),
      if (household.canChange('enabled_currencies'))
        settingRow(
          title: strings.additionalCurrencies,
          shown: strings.additionalCurrencyCount(additional),
          onTap: () => _chooseCurrencies(household, choices),
        ),
      _choice(household, 'country', strings.country, choices.countries),
      _choice(household, 'timezone', strings.timezone, choices.timezones),
      _choice(household, 'date_format', strings.dateFormat, choices.dateFormats),
      _choice(household, 'locale', strings.serverLanguage, choices.languages,
          hint: strings.serverLanguageHint),
    ];
  }

  List<Widget> _budgetRows(AccountSettingsStrings strings, HouseholdSettings household) => [
        settingChoice(
          field: 'month_start_day',
          title: strings.monthStart,
          hint: strings.monthStartHint,
          choices: [
            for (var day = 1; day <= _lastMonthStartDay; day++)
              SettingChoice(value: '$day', label: strings.dayOfMonth(day)),
          ],
          selected: '${household.monthStartDay}',
          onChosen: (day) => saveHousehold('month_start_day', int.parse(day)),
        ),
        ...[
          _switch(household, 'investment_contributions_as_spending', strings.investmentAsSpending,
              strings.investmentAsSpendingHint),
          _switch(household, 'personal_budgets', strings.personalBudgets,
              strings.personalBudgetsHint),
          if (household.isOn('personal_budgets'))
            _switch(household, 'household_budget_enabled', strings.householdBudget,
                strings.householdBudgetHint),
        ].nonNulls,
      ];

  Widget _sharingRow(AccountSettingsStrings strings, HouseholdSettings household) => _choice(
        household,
        'default_account_sharing',
        strings.newAccounts,
        [
          SettingChoice(value: 'shared', label: strings.sharedByDefault),
          SettingChoice(value: 'private', label: strings.privateByDefault),
        ],
      );

  Widget _shareRow(AccountSettingsStrings strings, BudgetShare share) => settingChoice(
        field: share.memberId,
        title: share.memberName,
        choices: [
          SettingChoice(value: '', label: strings.noAccess),
          SettingChoice(value: 'read_only', label: strings.mayView),
          SettingChoice(value: 'read_write', label: strings.mayEdit),
        ],
        selected: share.permission,
        onChosen: (permission) => save(
          share.memberId,
          (token) =>
              store.shareBudget(token, share.memberId, permission.isEmpty ? null : permission),
        ),
      );

  Widget _choice(
    HouseholdSettings household,
    String field,
    String title,
    List<SettingChoice> choices, {
    String? hint,
  }) =>
      settingChoice(
        field: field,
        title: title,
        hint: hint,
        choices: choices,
        selected: household.textOf(field),
        onChosen: (value) => saveHousehold(field, value),
      );

  Widget? _switch(HouseholdSettings household, String field, String title, String hint) {
    if (!household.canChange(field)) return null;
    return settingSwitch(
      field: field,
      title: title,
      hint: hint,
      isOn: household.isOn(field),
      onChanged: (isOn) => saveHousehold(field, isOn),
    );
  }

  static String _labelOf(List<SettingChoice> choices, String value) {
    final label = choices.where((choice) => choice.value == value).firstOrNull?.label;
    return label == null ? value : '$value · $label';
  }
}
