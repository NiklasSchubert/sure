import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/offline_transaction.dart';
import '../providers/auth_provider.dart';
import '../providers/transactions_provider.dart';
import '../theme/sure_spacing.dart';
import '../widgets/sure_button.dart';
import '../widgets/sure_card.dart';
import 'api/fork_api_client.dart';
import 'recurring_form_fields.dart';
import 'snack_bars.dart';
import 'strings/transaction_details_strings.dart';
import 'transaction_details_service.dart';
import 'transaction_edit_publisher.dart';

/// The investment activity of a transaction and its protection from bank syncs.
/// Each saves at once. Takes no room until the server has told about them, which
/// an older one does not.
class TransactionDetailsSection extends StatefulWidget {
  final OfflineTransaction transaction;

  /// Whether the page is saving, this section included.
  final bool isSaving;
  final ValueChanged<bool> onSavingChanged;
  final TransactionDetailsService? service;

  const TransactionDetailsSection({
    super.key,
    required this.transaction,
    required this.isSaving,
    required this.onSavingChanged,
    this.service,
  });

  @override
  State<TransactionDetailsSection> createState() => _TransactionDetailsSectionState();
}

class _TransactionDetailsSectionState extends State<TransactionDetailsSection> {
  late final TransactionDetailsService _service = widget.service ?? TransactionDetailsService();
  TransactionDetails? _details;
  bool _isUnlocking = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final id = widget.transaction.id;
    final accessToken = await context.read<AuthProvider>().getValidAccessToken();
    if (id == null || accessToken == null) return;
    try {
      final details = await _service.fetch(accessToken: accessToken, id: id);
      if (mounted) setState(() => _details = details);
    } on ForkApiException {
      // The page works without
    }
  }

  /// Tells the user how [write] went. Returns whether it was carried out.
  Future<bool> _save(
    Future<TransactionDetails> Function(String accessToken, String id) write, {
    required String doneMessage,
  }) async {
    final id = widget.transaction.id;
    if (widget.isSaving || id == null) return false;

    final strings = TransactionDetailsStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<AuthProvider>();
    widget.onSavingChanged(true);
    try {
      final accessToken = await auth.getValidAccessToken();
      if (accessToken == null) {
        messenger.showError(strings.signInAgain);
        return false;
      }
      final details = await write(accessToken, id);
      if (mounted) setState(() => _details = details);
      messenger.showSnackBar(SnackBar(content: Text(doneMessage)));
      return true;
    } on ForkApiException catch (e) {
      messenger.showError(e.mayHaveSucceeded ? strings.saveUnconfirmed : strings.failure(e));
      if (e.mayHaveSucceeded && mounted) await _load();
      return false;
    } finally {
      if (mounted) widget.onSavingChanged(false);
    }
  }

  Future<void> _unlock() async {
    final strings = TransactionDetailsStrings.of(context);
    final isConfirmed = await _confirmUnlock();
    if (!isConfirmed || !mounted) return;

    setState(() => _isUnlocking = true);
    await _save(
      (accessToken, id) => _service.unlock(accessToken: accessToken, id: id),
      doneMessage: strings.unlocked,
    );
    if (mounted) setState(() => _isUnlocking = false);
  }

  Future<bool> _confirmUnlock() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final strings = TransactionDetailsStrings.of(context);
        return AlertDialog(
          title: Text(strings.unlockQuestion),
          content: Text(strings.unlockWarning),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(AppLocalizations.of(context).commonCancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.unlock),
            ),
          ],
        );
      },
    );
    return confirmed ?? false;
  }

  Future<void> _setActivityLabel(String? label) async {
    if (label == _details?.activityLabel) return;
    final strings = TransactionDetailsStrings.of(context);
    final publisher = TransactionEditPublisher(
      transactionsProvider: context.read<TransactionsProvider>(),
    );
    await _save(doneMessage: strings.activitySaved, (accessToken, id) async {
      final details = await _service.setActivityLabel(label, accessToken: accessToken, id: id);
      // Some activities, such as an exchange, count towards no budget
      publisher
        ..refreshBudgets(accessToken: accessToken, changed: [widget.transaction])
        ..syncInBackground(accessToken: accessToken);
      return details;
    });
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    if (details == null) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (details.takesActivityLabel)
          Padding(padding: const EdgeInsets.only(top: 16), child: _activityField(details)),
        if (details.isProtectedFromSync)
          Padding(padding: const EdgeInsets.only(top: 16), child: _protection(details)),
      ],
    );
  }

  Widget _activityField(TransactionDetails details) {
    final strings = TransactionDetailsStrings.of(context);
    final label = details.activityLabel;
    if (!details.canUpdate || widget.isSaving) {
      return RecurringTapField(
        label: strings.activity,
        text: label == null ? strings.noActivity : strings.activityName(label),
        icon: Icons.arrow_drop_down,
        onTap: null,
      );
    }
    return RecurringSelect<String?>(
      label: strings.activity,
      selected: label,
      options: {
        null: strings.noActivity,
        for (final option in {...details.activityLabels, if (label != null) label})
          option: strings.activityName(option),
      },
      onSelected: _setActivityLabel,
    );
  }

  Widget _protection(TransactionDetails details) {
    final strings = TransactionDetailsStrings.of(context);
    return SureCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: SureSpacing.md,
        children: [
          Row(
            spacing: SureSpacing.md,
            children: [
              const Icon(Icons.lock_outline, size: 18),
              Expanded(
                child: Text(strings.protected, style: Theme.of(context).textTheme.titleSmall),
              ),
            ],
          ),
          RecurringHint(strings.protectedDescription),
          if (details.lockedFields.isNotEmpty)
            RecurringHint(strings.lockedFields(details.lockedFields)),
          if (details.canUpdate)
            SureButton(
              label: strings.unlock,
              variant: SureButtonVariant.outline,
              size: SureButtonSize.sm,
              loading: _isUnlocking,
              onPressed: widget.isSaving ? null : _unlock,
            ),
        ],
      ),
    );
  }
}
