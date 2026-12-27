import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/transactions_provider.dart';
import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'collapsing_page.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'managed_merchant.dart';
import 'merchant_logo.dart';
import 'merchant_rule.dart';
import 'merchant_rule_form_screen.dart';
import 'merchant_rule_transactions_screen.dart';
import 'strings/merchant_rule_strings.dart';
import 'transaction_edit_publisher.dart';

enum _Action { showTransactions, delete }

/// The rules that merge merchants automatically.
class MerchantRulesScreen extends StatefulWidget {
  /// Those a rule can lead to.
  final List<ManagedMerchant> merchants;
  final MerchantRuleService? service;

  /// Loads the transactions again after some got another merchant.
  final void Function(String accessToken)? syncTransactions;

  const MerchantRulesScreen({
    super.key,
    required this.merchants,
    this.service,
    this.syncTransactions,
  });

  @override
  State<MerchantRulesScreen> createState() => _MerchantRulesScreenState();
}

class _MerchantRulesScreenState extends State<MerchantRulesScreen> with ServerScreen {
  late final MerchantRuleService _service = widget.service ?? MerchantRuleService();

  // Kept, so that a change still reaches the lists when the user leaves meanwhile
  late final void Function(String accessToken) _syncTransactions;

  /// Null until loaded once.
  MerchantRules? _loaded;
  ForkApiException? _loadError;
  bool _isBusy = false;
  int _latestLoad = 0;

  @override
  void initState() {
    super.initState();
    _syncTransactions = widget.syncTransactions ?? _syncWith(context.read<TransactionsProvider>());
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  static void Function(String) _syncWith(TransactionsProvider transactions) {
    final publisher = TransactionEditPublisher(transactionsProvider: transactions);
    return (accessToken) => publisher.syncInBackground(accessToken: accessToken);
  }

  Future<void> _refresh() async {
    final token = await accessToken();
    if (!mounted) return;
    if (token == null) {
      setState(() => _loadError = const ForkApiException(401));
      return;
    }
    await _load(token);
  }

  Future<void> _load(String token) async {
    final load = ++_latestLoad;
    try {
      final loaded = await _service.fetchAll(accessToken: token);
      if (!mounted || load != _latestLoad) return;
      setState(() {
        _loaded = loaded;
        _loadError = null;
      });
    } on ForkApiException catch (e) {
      if (!mounted || load != _latestLoad) return;
      setState(() => _loadError = e);
    }
  }

  Future<MerchantRule> _save(MerchantRule? rule, MerchantRuleDraft draft) async {
    final token = await accessToken();
    if (token == null) throw const ForkApiException(401);
    try {
      return await (rule == null
          ? _service.create(accessToken: token, draft: draft)
          : _service.update(accessToken: token, id: rule.id, draft: draft));
    } finally {
      if (mounted) unawaited(_load(token));
    }
  }

  Future<void> _openForm([MerchantRule? rule]) async {
    final strings = MerchantRuleStrings.of(context);
    final saved = await Navigator.of(context).push(
      BankSyncScope.route<MerchantRule>(
        context,
        (_) => MerchantRuleFormScreen(
          rule: rule,
          merchants: widget.merchants,
          onSave: (draft) => _save(rule, draft),
        ),
      ),
    );
    if (saved == null || !mounted) return;
    showMessage(strings.saved);
    await _run((token) async {
      final preview = await _service.preview(accessToken: token, id: saved.id);
      if (preview.matchingCount > 0 && isOnTop) _openTransactions(saved);
    });
  }

  void _openTransactions(MerchantRule rule) {
    Navigator.of(context).push(
      BankSyncScope.route<void>(
        context,
        (_) => MerchantRuleTransactionsScreen(
          rule: rule,
          service: _service,
          onTransactionsChanged: _syncTransactions,
        ),
      ),
    );
  }

  Future<void> _run(Future<void> Function(String token) action) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final strings = MerchantRuleStrings.of(context);
    final token = await accessToken();
    try {
      if (token != null) await action(token);
    } on ForkApiException catch (e) {
      showError(strings.failure(e));
      if (mounted && token != null && !e.wasNeverSent) unawaited(_load(token));
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _setRecognizesBrands(bool enabled) => _run((token) async {
        await _service.setRecognizesBrands(accessToken: token, enabled: enabled);
        await _load(token);
      });

  Future<void> _delete(MerchantRule rule) async {
    final strings = MerchantRuleStrings.of(context);
    int? matchedCount;
    await _run((token) async {
      final preview = await _service.preview(accessToken: token, id: rule.id);
      matchedCount = preview.matchedCount;
    });
    final count = matchedCount;
    if (count == null || !isOnTop) return;

    final undoesMatches = await _confirmDeletion(count);
    if (undoesMatches == null || !mounted) return;
    await _run((token) async {
      try {
        await _service.delete(accessToken: token, id: rule.id, undoesMatches: undoesMatches);
        showMessage(strings.deleted);
      } finally {
        if (undoesMatches) _syncTransactions(token);
      }
      if (mounted) await _load(token);
    });
  }

  /// Completes with whether to undo past matches too, null when cancelled.
  Future<bool?> _confirmDeletion(int matchedCount) => showDialog<bool>(
        context: context,
        builder: (_) => _DeleteRuleDialog(matchedCount: matchedCount),
      );

  @override
  Widget build(BuildContext context) {
    final strings = MerchantRuleStrings.of(context);
    final loaded = _loaded;
    final canChange = loaded != null && loaded.canChange && _loadError == null && !_isBusy;
    return CollapsingPage(
      title: strings.title,
      belowHeader: _isBusy ? const LinearProgressIndicator() : null,
      onRefresh: loaded == null ? null : _refresh,
      floatingActionButton: canChange
          ? PageActionButton(onPressed: _openForm, icon: Icons.add, label: strings.newRule)
          : null,
      slivers: loaded == null
          ? [PageFill(child: _buildMissing(strings))]
          : _buildList(strings, loaded, canChange),
    );
  }

  Widget _buildMissing(MerchantRuleStrings strings) {
    final error = _loadError;
    if (error == null) return const CircularProgressIndicator();
    return PageMessage.failed(
      isOffline: error.isNetworkError,
      message: strings.failure(error, fallback: strings.loadFailed),
      onRetry: _refresh,
    );
  }

  List<Widget> _buildList(MerchantRuleStrings strings, MerchantRules loaded, bool canChange) {
    final (:rules, canChange: _, :recognizesBrands) = loaded;
    final error = _loadError;
    return [
      PageList(
        children: [
          if (error != null)
            PageNotice(
              icon: Icons.cloud_off,
              text: strings.failure(error, fallback: strings.loadFailed),
              onRetry: _refresh,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(SureSpacing.xl, SureSpacing.md, SureSpacing.xl, 0),
            child: Text(strings.info),
          ),
          if (recognizesBrands != null)
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl),
              title: Text(strings.recognizeBrands),
              subtitle: Text(strings.recognizeBrandsHint),
              value: recognizesBrands,
              onChanged: canChange ? _setRecognizesBrands : null,
            ),
          if (rules.isEmpty) PageMessage(icon: Icons.rule, title: strings.empty),
        ],
      ),
      RowSection.builder(
        rowCount: rules.length,
        rowBuilder: (_, index) => _buildRow(strings, rules[index], canChange),
      ),
      if (!canChange) const PageEndGap(),
    ];
  }

  Widget _buildRow(MerchantRuleStrings strings, MerchantRule rule, bool canChange) {
    final details = [strings.description(rule), strings.origin(rule.origin)].nonNulls;
    return ListTile(
      contentPadding: const EdgeInsets.only(left: SureSpacing.xl, right: SureSpacing.xs),
      leading: MerchantAvatar(merchant: rule.merchant),
      title: Text(rule.merchant.name),
      subtitle: Text(details.join('\n')),
      onTap: canChange ? () => _openForm(rule) : null,
      trailing: canChange
          ? PopupMenuButton<_Action>(
              onSelected: (action) => switch (action) {
                _Action.showTransactions => _openTransactions(rule),
                _Action.delete => _delete(rule),
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: _Action.showTransactions,
                  child: Text(strings.existingTransactions),
                ),
                PopupMenuItem(
                  value: _Action.delete,
                  child: Text(AppLocalizations.of(context).commonDelete),
                ),
              ],
            )
          : null,
    );
  }
}

/// Pops with whether to undo past matches too.
class _DeleteRuleDialog extends StatefulWidget {
  final int matchedCount;

  const _DeleteRuleDialog({required this.matchedCount});

  @override
  State<_DeleteRuleDialog> createState() => _DeleteRuleDialogState();
}

class _DeleteRuleDialogState extends State<_DeleteRuleDialog> {
  bool _undoesMatches = false;

  @override
  Widget build(BuildContext context) {
    final strings = MerchantRuleStrings.of(context);
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(strings.deleteQuestion),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(strings.deleteExplanation),
            if (widget.matchedCount > 0)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(strings.alsoUndo(widget.matchedCount)),
                value: _undoesMatches,
                onChanged: (undoes) => setState(() => _undoesMatches = undoes ?? false),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_undoesMatches),
          style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          child: Text(l.commonDelete),
        ),
      ],
    );
  }
}
