import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/user.dart';
import '../providers/auth_provider.dart';
import 'account_manage_service.dart';
import 'account_order.dart';
import 'account_settings.dart';
import 'account_settings_store.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'busy.dart';
import 'category_change_publisher.dart';
import 'collapsing_page.dart';
import 'import_export_widgets.dart';
import 'insights_feed.dart';
import 'list_page_parts.dart';
import 'setting_choice_sheet.dart';
import 'setting_text_form.dart';
import 'strings/account_settings_strings.dart';

/// A page with settings of the user or the household. It loads and saves them, and
/// brings up to date what depends on them.
mixin AccountSettingsPage<T extends StatefulWidget> on ServerScreen<T> {
  /// Fields that change which budgets there are, or what they add up.
  static const _budgetFields = {
    'month_start_day',
    'personal_budgets',
    'household_budget_enabled',
    'investment_contributions_as_spending',
    'preview_features_enabled',
  };

  AccountSettingsStore get store;

  ForkApiException? _loadError;

  /// False while the settings are from the cache.
  bool _isUpToDate = false;

  /// The one being saved.
  String? _savingField;

  bool get isSaving => _savingField != null;
  bool isSavingField(String field) => _savingField == field;
  bool get canSave => _isUpToDate && !isSaving;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_open()));
  }

  Future<void> _open() async {
    await store.open();
    if (mounted) await reload();
  }

  Future<void> reload() async {
    final auth = context.read<AuthProvider>();
    final token = await accessToken();
    ForkApiException? error;
    if (token == null) {
      error = const ForkApiException(401);
    } else {
      try {
        await store.load(token);
        await _showUser(auth);
      } on ForkApiException catch (e) {
        error = e;
      }
    }
    if (!mounted) return;
    setState(() {
      _loadError = error;
      _isUpToDate = error == null;
    });
  }

  Future<void> _showUser(AuthProvider auth) async {
    final user = store.user;
    if (user != null) await auth.showChangedUser(User.fromJson(user.toJson()));
  }

  /// Sends a change of [field] and publishes it, also when the user has left.
  ///
  /// @throws [ForkApiException]
  Future<void> send(String field, Future<void> Function(String token) request) async {
    final auth = context.read<AuthProvider>();
    setState(() => _savingField = field);
    try {
      final token = await accessToken();
      if (token == null) throw const ForkApiException(401);
      await request(token);
      await _showUser(auth);
      if (_budgetFields.contains(field)) categoryRevision.value++;
      if (field == 'preview_features_enabled') unawaited(_reloadInsights(token));
      if (field == 'default_account_order') unawaited(_reloadAccountOrder(token));
    } on ForkApiException catch (e) {
      if (e.mayHaveSucceeded && mounted) unawaited(reload());
      rethrow;
    } finally {
      if (mounted) setState(() => _savingField = null);
    }
  }

  static Future<void> _reloadInsights(String token) async {
    try {
      await InsightsFeed.instance.load(token);
    } on ForkApiException {
      // Without preview features the server refuses, which empties the list
    }
  }

  static Future<void> _reloadAccountOrder(String token) => AccountOrder.instance
      .refresh(() => AccountManageService().fetchOrder(accessToken: token));

  /// Like [send], but tells the user what went wrong.
  Future<void> save(
    String field,
    Future<void> Function(String token) request, {
    String? doneMessage,
  }) async {
    final strings = AccountSettingsStrings.of(context);
    try {
      await send(field, request);
      if (doneMessage != null) showMessage(doneMessage);
    } on ForkApiException catch (e) {
      showError(strings.failure(e));
    }
  }

  Future<void> saveUser(String field, Object? value) =>
      save(field, (token) => store.updateUser(token, {field: value}));

  Future<void> saveHousehold(String field, Object? value) =>
      save(field, (token) => store.updateHousehold(token, {field: value}));

  Future<void> openTexts({
    required String title,
    required List<SettingText> texts,
    required String field,
    required Future<void> Function(String token, List<String> entered) request,
  }) =>
      Navigator.of(context).push(
        BankSyncScope.route<void>(
          context,
          (_) => SettingTextForm(
            title: title,
            texts: texts,
            onSave: (entered) => send(field, (token) => request(token, entered)),
          ),
        ),
      );

  Widget settingSwitch({
    required String field,
    required String title,
    required String hint,
    required bool isOn,
    required ValueChanged<bool>? onChanged,
  }) =>
      SwitchListTile(
        title: BusySwitchTitle(title, isBusy: isSavingField(field)),
        subtitle: Text(hint),
        value: isOn,
        onChanged: canSave ? onChanged : null,
      );

  Widget settingRow({
    String? field,
    required String title,
    required String shown,
    required VoidCallback? onTap,
  }) =>
      ListTile(
        title: Text(title),
        subtitle: Text(shown),
        trailing: switch (onTap) {
          _ when field != null && isSavingField(field) => const BusySpinner(),
          null => null,
          _ => const Icon(Icons.chevron_right),
        },
        onTap: canSave ? onTap : null,
      );

  /// A row that opens a list of [choices].
  Widget settingChoice({
    required String field,
    required String title,
    String? hint,
    required List<SettingChoice> choices,
    required String? selected,
    required ValueChanged<String> onChosen,
  }) {
    final chosen = choices.where((choice) => choice.value == (selected ?? '')).firstOrNull;
    final label = chosen?.label ?? selected ?? AccountSettingsStrings.of(context).notSet;
    return settingRow(
      field: field,
      title: title,
      shown: hint == null ? label : '$label\n$hint',
      onTap: () async {
        final picked = await showSettingChoices(
          context,
          title: title,
          choices: choices,
          selected: chosen,
        );
        if (picked != null && picked.value != chosen?.value && mounted) onChosen(picked.value);
      },
    );
  }

  Widget buildPage(
    BuildContext context, {
    required String title,
    required List<Widget> Function(
      UserSettings user,
      HouseholdSettings household,
      SettingChoices choices,
    ) sections,
  }) {
    final strings = AccountSettingsStrings.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final user = store.user;
        final household = store.household;
        final choices = store.choices;
        final error = _loadError;
        final isLoaded = user != null && household != null && choices != null;
        final isLoading = isLoaded && !_isUpToDate && error == null;

        return CollapsingPage(
          title: title,
          belowHeader: isLoading ? const LinearProgressIndicator() : null,
          onRefresh: isLoaded && !isSaving ? reload : null,
          slivers: [
            if (!isLoaded)
              PageFill(
                child: error == null
                    ? const CircularProgressIndicator()
                    : PageMessage.failed(
                        isOffline: error.isNetworkError,
                        message: strings.loadFailure(error),
                        onRetry: reload,
                      ),
              )
            else ...[
              if (error != null)
                SliverToBoxAdapter(
                  child: PageNotice(
                    icon: error.isNetworkError ? Icons.cloud_off : Icons.error_outline,
                    text: strings.outdated(error),
                    onRetry: reload,
                  ),
                ),
              ...sections(user, household, choices),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ],
        );
      },
    );
  }
}
