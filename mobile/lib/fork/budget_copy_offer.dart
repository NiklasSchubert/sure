import 'package:flutter/material.dart';

import '../services/log_service.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../widgets/sure_button.dart';
import 'api/fork_api_client.dart';
import 'budget_copy_service.dart';
import 'budget_failure.dart';
import 'snack_bars.dart';
import 'strings/budget_strings.dart';

/// Offers to set up budgets of [month] from the last ones: the one shown, and
/// those the month does not have yet. Shows [fallback] unless the budget shown
/// can be copied.
///
/// Asks the server once, so give it a new key when the month is loaded again.
class BudgetCopyOffer extends StatefulWidget {
  final DateTime month;

  /// Null when the month has no budget.
  final String? budgetId;
  final Future<String?> Function() accessToken;

  /// Called when the month may have changed, even after this widget is gone,
  /// with the id of the budget that was set up.
  final void Function(String? budgetId) onChanged;

  /// Null when the budget shown is set up.
  final Widget? fallback;
  final BudgetCopyService? service;

  const BudgetCopyOffer({
    super.key,
    required this.month,
    required this.budgetId,
    required this.accessToken,
    required this.onChanged,
    required this.fallback,
    this.service,
  });

  @override
  State<BudgetCopyOffer> createState() => _BudgetCopyOfferState();
}

class _BudgetCopyOfferState extends State<BudgetCopyOffer> {
  late final BudgetCopyService _service = widget.service ?? BudgetCopyService();

  /// Null until the server has answered.
  BudgetCopyOptions? _options;
  BudgetCopyOption? _copying;

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  Future<void> _loadOptions() async {
    final options = await _fetchOptions();
    if (mounted) setState(() => _options = options);
  }

  Future<BudgetCopyOptions> _fetchOptions() async {
    final token = await widget.accessToken();
    if (token == null) return const BudgetCopyOptions();

    try {
      final options = await _service.fetchOptions(accessToken: token, month: widget.month);
      return options.besides(widget.budgetId);
    } on ForkApiException catch (e) {
      LogService.instance.warning('BudgetCopyOffer', 'Could not ask for a budget to copy: $e');
      return const BudgetCopyOptions();
    }
  }

  Future<void> _copy(BudgetCopyOption option) async {
    if (_copying != null) return;

    final strings = BudgetStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final locale = Localizations.localeOf(context);
    // The user may move on to another month, which removes this widget
    final onChanged = widget.onChanged;
    void complain(String message) => messenger.showError(message);

    setState(() => _copying = option);
    try {
      final token = await widget.accessToken();
      if (token == null) return complain(strings.signInAgain);

      final budgetId = await _service.copy(accessToken: token, month: widget.month, option: option);
      final copied = strings.budgetCopied(option.sourceName.inLanguage(locale));
      messenger.showSnackBar(SnackBar(content: Text(copied)));
      onChanged(budgetId);
    } on ForkApiException catch (e) {
      complain(_failureMessage(e, strings));
      // Refused or unanswered, the offer may be out of date
      if (!e.isUnauthorized && !e.wasNeverSent) onChanged(null);
    } finally {
      if (mounted) setState(() => _copying = null);
    }
  }

  static String _failureMessage(ForkApiException error, BudgetStrings strings) {
    if (error.errorCode == 'already_initialized') return strings.alreadySetUp;
    return budgetFailureMessage(
      error,
      strings,
      unsupported: strings.copyUnsupported,
      fallback: strings.copyFailed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final options = _options;
    final fallback = widget.fallback;
    if (options == null) {
      if (fallback == null) return const SizedBox.shrink();
      return const Padding(
        padding: EdgeInsets.only(top: SureSpacing.huge),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final coversShownBudget = options.all.any((option) => option.targetId == widget.budgetId);
    return Column(
      children: [
        if (fallback != null && !coversShownBudget) fallback,
        if (options.all.isNotEmpty) _buildOffer(context, options),
      ],
    );
  }

  Widget _buildOffer(BuildContext context, BudgetCopyOptions options) {
    final strings = BudgetStrings.of(context);
    final locale = Localizations.localeOf(context);
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(top: SureSpacing.huge),
      child: Column(
        children: [
          Icon(Icons.copy_outlined, size: 32, color: palette.textSubdued),
          const SizedBox(height: SureSpacing.md),
          Text(strings.setUpBudget, textAlign: TextAlign.center, style: textTheme.titleMedium),
          for (final option in options.all) ...[
            const SizedBox(height: SureSpacing.xl),
            if (options.hasPersonalBudgets)
              Text(option.ownerName ?? strings.household, style: textTheme.titleSmall),
            Text(
              strings.copyOffer(
                target: option.targetName.inLanguage(locale),
                source: option.sourceName.inLanguage(locale),
              ),
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: palette.textSecondary),
            ),
            const SizedBox(height: SureSpacing.md),
            SureButton(
              label: strings.copyBudget,
              loading: _copying == option,
              onPressed: _copying != null ? null : () => _copy(option),
            ),
          ],
        ],
      ),
    );
  }
}
