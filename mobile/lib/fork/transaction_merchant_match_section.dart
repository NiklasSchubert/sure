import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/offline_transaction.dart';
import '../providers/auth_provider.dart';
import '../providers/transactions_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../theme/sure_tokens.dart';
import '../widgets/sure_button.dart';
import '../widgets/sure_card.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'list_page_parts.dart';
import 'merchant_rule.dart';
import 'snack_bars.dart';
import 'strings/merchant_rule_strings.dart';
import 'transaction_edit_publisher.dart';
import 'unsaved_edits_guard.dart';

/// Says why the transaction got its merchant automatically, and undoes it. Shows
/// nothing for any other merchant, or when the server does not tell.
class TransactionMerchantMatchSection extends StatefulWidget {
  final OfflineTransaction transaction;
  final bool Function() hasUnsavedEdits;

  /// Whether the page is saving, undoing included.
  final bool isSaving;
  final ValueChanged<bool> onWorkingChanged;

  /// Fires once the merchant changed, while the page is on top.
  final VoidCallback onUndone;

  const TransactionMerchantMatchSection({
    super.key,
    required this.transaction,
    required this.hasUnsavedEdits,
    required this.isSaving,
    required this.onWorkingChanged,
    required this.onUndone,
  });

  @override
  State<TransactionMerchantMatchSection> createState() => _TransactionMerchantMatchSectionState();
}

class _TransactionMerchantMatchSectionState extends State<TransactionMerchantMatchSection> {
  final _service = MerchantRuleService();
  MerchantMatch? _match;
  bool _isUndoing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final id = widget.transaction.id;
    if (id == null) return;
    final token = await context.read<AuthProvider>().getValidAccessToken();
    if (token == null) return;
    try {
      final match = await _service.fetchMatch(accessToken: token, transactionId: id);
      if (mounted) setState(() => _match = match);
    } on ForkApiException {
      // Only an explanation is missing then
    }
  }

  Future<void> _undo() async {
    final id = widget.transaction.id;
    if (id == null || isBlockedByUnsavedEdits(context, widget.hasUnsavedEdits)) return;

    final strings = MerchantRuleStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<AuthProvider>();
    final publisher =
        TransactionEditPublisher(transactionsProvider: context.read<TransactionsProvider>());
    final page = ModalRoute.of(context);

    setState(() => _isUndoing = true);
    final isUndone = await tellingWork(
      (isWorking) {
        if (mounted) widget.onWorkingChanged(isWorking);
      },
      () => _sendUndo(id, strings, messenger, auth, publisher),
    );
    if (!mounted) return;
    setState(() => _isUndoing = false);
    if (isUndone && (page?.isCurrent ?? false)) widget.onUndone();
  }

  Future<bool> _sendUndo(
    String id,
    MerchantRuleStrings strings,
    ScaffoldMessengerState messenger,
    AuthProvider auth,
    TransactionEditPublisher publisher,
  ) async {
    final token = await auth.getValidAccessToken();
    if (token == null) {
      messenger.showError(strings.signInAgain);
      return false;
    }
    try {
      final saved = await _service.undoMatch(accessToken: token, transactionId: id);
      await publisher.publish(accessToken: token, before: widget.transaction, saved: saved);
      messenger.showSnackBar(SnackBar(content: Text(strings.undone)));
      return true;
    } on ForkApiException catch (e) {
      messenger.showError(strings.failure(e));
      if (!e.wasNeverSent) publisher.syncInBackground(accessToken: token);
      if (!e.isNetworkError) await _load();
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final match = _match;
    if (match == null) return const SizedBox.shrink();

    final strings = MerchantRuleStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final palette = SureColors.of(context).palette;
    return SureCard(
      margin: pageCardMargin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.merge, size: 18, color: palette.textSecondary),
              const SizedBox(width: SureSpacing.md),
              Expanded(
                child: Text(
                  strings.matchedAutomatically,
                  style: textTheme.titleSmall?.copyWith(
                    color: palette.textPrimary,
                    fontWeight: SureTokens.weightSemibold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: SureSpacing.sm),
          Text(
            strings.reason(match),
            style: textTheme.bodySmall?.copyWith(color: palette.textSecondary),
          ),
          if (match.canUndo) ...[
            const SizedBox(height: SureSpacing.lg),
            SureButton(
              label: strings.undo,
              variant: SureButtonVariant.outline,
              size: SureButtonSize.sm,
              loading: _isUndoing,
              onPressed: widget.isSaving || _isUndoing ? null : _undo,
            ),
          ],
        ],
      ),
    );
  }
}
