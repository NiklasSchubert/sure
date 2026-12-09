import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/offline_transaction.dart';
import '../providers/auth_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../theme/sure_tokens.dart';
import '../widgets/sure_button.dart';
import '../widgets/sure_card.dart';
import 'fork_strings.dart';
import 'recurring_service.dart';
import 'transaction_meta_store.dart';

/// The web transaction drawer's "Recurring transaction" setting.
class TransactionRecurringSection extends StatefulWidget {
  final OfflineTransaction transaction;
  final bool enabled;
  final RecurringService? service;
  final Future<String?> Function()? accessTokenLoader;

  const TransactionRecurringSection({
    super.key,
    required this.transaction,
    this.enabled = true,
    this.service,
    this.accessTokenLoader,
  });

  @override
  State<TransactionRecurringSection> createState() =>
      _TransactionRecurringSectionState();
}

class _TransactionRecurringSectionState
    extends State<TransactionRecurringSection> {
  late final RecurringService _service = widget.service ?? RecurringService();
  bool _isMarking = false;
  bool _isRecurring = false;

  Future<void> _markAsRecurring() async {
    final transactionId = widget.transaction.id;
    if (transactionId == null) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isMarking = true);
    final loadToken = widget.accessTokenLoader ??
        context.read<AuthProvider>().getValidAccessToken;
    final token = await loadToken();
    if (token == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text(ForkStrings.signInAgain)),
      );
      if (mounted) setState(() => _isMarking = false);
      return;
    }

    final (message, isRecurring) = await _requestMarking(token, transactionId);
    messenger.showSnackBar(SnackBar(content: Text(message)));
    if (!mounted) return;
    setState(() {
      _isMarking = false;
      _isRecurring = isRecurring;
    });
  }

  Future<(String message, bool isRecurring)> _requestMarking(
    String token,
    String transactionId,
  ) async {
    try {
      final outcome = await _service.markAsRecurring(
        accessToken: token,
        transactionId: transactionId,
      );
      return switch (outcome) {
        MarkRecurringOutcome.created => (ForkStrings.markedAsRecurring, true),
        MarkRecurringOutcome.alreadyRecurring => (
            ForkStrings.alreadyRecurring,
            true
          ),
        MarkRecurringOutcome.transactionNotFound => (
            ForkStrings.transactionNotFound,
            false
          ),
        MarkRecurringOutcome.unsupportedByServer => (
            ForkStrings.markRecurringUnsupported,
            false
          ),
      };
    } on RecurringApiException catch (e) {
      final message = e.isUnauthorized
          ? ForkStrings.signInAgain
          : ForkStrings.markRecurringFailed;
      return (message, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = TransactionMetaStore.instance.get(widget.transaction.id);
    if (meta.isTransfer) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final palette = SureColors.of(context).palette;

    return SureCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.event_repeat, size: 18, color: palette.textSecondary),
              const SizedBox(width: SureSpacing.md),
              Expanded(
                child: Text(
                  ForkStrings.recurringTransaction,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: palette.textPrimary,
                    fontWeight: SureTokens.weightSemibold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: SureSpacing.sm),
          Text(
            ForkStrings.recurringTransactionDescription,
            style: theme.textTheme.bodySmall?.copyWith(
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(height: SureSpacing.lg),
          Align(
            alignment: Alignment.centerLeft,
            child: SureButton(
              label: _isRecurring
                  ? ForkStrings.alreadyRecurring
                  : ForkStrings.markAsRecurring,
              variant: SureButtonVariant.outline,
              size: SureButtonSize.sm,
              leading: const Icon(Icons.repeat, size: 16),
              loading: _isMarking,
              onPressed: _isRecurring || !widget.enabled ? null : _markAsRecurring,
            ),
          ),
        ],
      ),
    );
  }
}
