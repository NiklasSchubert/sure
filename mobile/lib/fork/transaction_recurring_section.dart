import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/offline_transaction.dart';
import '../providers/auth_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../theme/sure_tokens.dart';
import '../widgets/sure_button.dart';
import '../widgets/sure_card.dart';
import 'api/fork_api_client.dart';
import 'recurring_service.dart';
import 'strings/recurring_strings.dart';
import 'snack_bars.dart';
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

  /// Whether there is anything to show for a transaction with [meta].
  static bool isOfferedFor(TransactionMeta meta) => !meta.isTransfer;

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

    final strings = RecurringStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isMarking = true);
    final loadToken = widget.accessTokenLoader ??
        context.read<AuthProvider>().getValidAccessToken;
    final token = await loadToken();
    if (token == null) {
      messenger.showError(strings.signInAgain);
      if (mounted) setState(() => _isMarking = false);
      return;
    }

    final (message, isRecurring) = await _requestMarking(token, transactionId, strings);
    if (isRecurring) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } else {
      messenger.showError(message);
    }
    if (!mounted) return;
    setState(() {
      _isMarking = false;
      _isRecurring = isRecurring;
    });
  }

  Future<(String message, bool isRecurring)> _requestMarking(
    String token,
    String transactionId,
    RecurringStrings strings,
  ) async {
    try {
      final outcome = await _service.markAsRecurring(
        accessToken: token,
        transactionId: transactionId,
      );
      return switch (outcome) {
        MarkRecurringOutcome.created => (strings.markedAsRecurring, true),
        MarkRecurringOutcome.alreadyRecurring => (
            strings.alreadyRecurring,
            true
          ),
        MarkRecurringOutcome.transactionNotFound => (
            strings.transactionNotFound,
            false
          ),
        MarkRecurringOutcome.unsupportedByServer => (
            strings.markUnsupported,
            false
          ),
      };
    } on ForkApiException catch (e) {
      final message = switch (e) {
        _ when e.isUnsentWrite => strings.neverSent,
        _ when e.isUnauthorized => strings.signInAgain,
        _ => strings.markFailed,
      };
      return (message, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = TransactionMetaStore.instance.get(widget.transaction.id);
    if (!TransactionRecurringSection.isOfferedFor(meta)) return const SizedBox.shrink();

    final strings = RecurringStrings.of(context);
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
                  strings.recurringTransaction,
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
            strings.recurringTransactionDescription,
            style: theme.textTheme.bodySmall?.copyWith(
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(height: SureSpacing.lg),
          Align(
            alignment: Alignment.centerLeft,
            child: SureButton(
              label: _isRecurring
                  ? strings.alreadyRecurring
                  : strings.markAsRecurring,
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
