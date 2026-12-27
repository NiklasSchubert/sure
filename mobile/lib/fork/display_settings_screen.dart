import 'package:flutter/material.dart';

import 'account_settings.dart';
import 'account_settings_page.dart';
import 'account_settings_store.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'strings/account_settings_strings.dart';

class DisplaySettingsScreen extends StatefulWidget {
  final AccountSettingsStore? store;

  const DisplaySettingsScreen({super.key, this.store});

  @override
  State<DisplaySettingsScreen> createState() => _DisplaySettingsScreenState();
}

class _DisplaySettingsScreenState extends State<DisplaySettingsScreen>
    with ServerScreen, AccountSettingsPage {
  @override
  late final AccountSettingsStore store = widget.store ?? AccountSettingsStore.instance;

  @override
  Widget build(BuildContext context) {
    final strings = AccountSettingsStrings.of(context);
    return buildPage(
      context,
      title: strings.display,
      sections: (user, _, choices) => [
        RowSection(
          title: strings.features,
          rows: [
            if (user.canChange('ai_enabled')) _buildAiSwitch(strings, user),
            _buildSwitch(user, 'preview_features_enabled', strings.previewFeatures,
                strings.previewFeaturesHint),
          ],
        ),
        RowSection(
          rows: [
            settingChoice(
              field: 'default_account_order',
              title: strings.accountOrder,
              hint: strings.accountOrderHint,
              choices: choices.accountOrders,
              selected: user.textOf('default_account_order'),
              onChosen: (order) => saveUser('default_account_order', order),
            ),
          ],
        ),
        RowSection(
          title: strings.webApp,
          rows: [
            settingChoice(
              field: 'locale',
              title: strings.webLanguage,
              hint: strings.webLanguageHint,
              choices: [
                SettingChoice(value: '', label: strings.browserLanguage),
                ...choices.languages,
              ],
              selected: user.textOf('locale'),
              onChosen: (language) => saveUser('locale', language.isEmpty ? null : language),
            ),
            _buildSwitch(user, 'show_split_grouped', strings.splitGrouped, strings.splitGroupedHint),
            _buildSwitch(user, 'show_balance_updates', strings.balanceUpdates,
                strings.balanceUpdatesHint),
            settingSwitch(
              field: 'rule_prompts_disabled',
              title: strings.ruleSuggestions,
              hint: strings.ruleSuggestionsHint,
              isOn: !user.isOn('rule_prompts_disabled'),
              onChanged: (isOn) => saveUser('rule_prompts_disabled', !isOn),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAiSwitch(AccountSettingsStrings strings, UserSettings user) => settingSwitch(
        field: 'ai_enabled',
        title: strings.ai,
        hint: user.isAiAvailable ? strings.aiHint : strings.aiUnavailable,
        isOn: user.isOn('ai_enabled'),
        onChanged: user.isAiAvailable ? (isOn) => saveUser('ai_enabled', isOn) : null,
      );

  Widget _buildSwitch(UserSettings user, String field, String title, String hint) => settingSwitch(
        field: field,
        title: title,
        hint: hint,
        isOn: user.isOn(field),
        onChanged: (isOn) => saveUser(field, isOn),
      );
}
