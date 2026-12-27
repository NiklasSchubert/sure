import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_spacing.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'decimal_text.dart';
import 'device_locale.dart';
import 'list_page_parts.dart';
import 'recurring_form_fields.dart';
import 'sheet_body.dart';
import 'strings/rule_strings.dart';
import 'transaction_rule.dart';

/// Shows what a rule matches. With a [runExplanation] it asks whether to run it,
/// and completes with true once the user agreed.
Future<bool> showRuleMatches(
  BuildContext context, {
  required String title,
  required Future<RulePreview> Function() load,
  String? runExplanation,
}) async {
  final agreed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _RuleMatchesSheet(title: title, load: load, runExplanation: runExplanation),
  );
  return agreed == true;
}

class _RuleMatchesSheet extends StatefulWidget {
  final String title;
  final Future<RulePreview> Function() load;
  final String? runExplanation;

  const _RuleMatchesSheet({
    required this.title,
    required this.load,
    required this.runExplanation,
  });

  @override
  State<_RuleMatchesSheet> createState() => _RuleMatchesSheetState();
}

class _RuleMatchesSheetState extends State<_RuleMatchesSheet> {
  static const _costDecimals = 4;

  RulePreview? _preview;
  ForkApiException? _failure;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final preview = await widget.load();
      if (mounted) setState(() => _preview = preview);
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _failure = e);
    }
  }

  List<Widget> _content(RuleStrings strings) {
    final preview = _preview;
    if (preview != null) return _explanations(preview, strings);
    final failure = _failure;
    if (failure == null) return const [Center(child: BusySpinner())];
    return [
      Text(strings.loadFailure(failure, strings.affectedUnknown), textAlign: TextAlign.center),
      Center(child: RetryButton(onRetry: _load)),
    ];
  }

  List<Widget> _explanations(RulePreview preview, RuleStrings strings) {
    final count = preview.matchCount;
    final visibleCount = preview.visibleMatchCount;
    final hiddenCount = count == null || visibleCount == null ? 0 : count - visibleCount;
    final runExplanation = widget.runExplanation;
    final estimate = preview.aiEstimate;
    final cost = estimate?.costUsd;

    return [
      Text(
        count == null ? strings.matchCountUnknown : strings.matchCount(count),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      if (hiddenCount > 0) Text(strings.hiddenMatches(hiddenCount)),
      if (runExplanation != null) Text(runExplanation),
      if (preview.activeRulesAbove > 0) Text(strings.rulesAbove(preview.activeRulesAbove)),
      if (estimate != null)
        Text(
          cost == null
              ? strings.aiCostUnknown
              : strings.aiCost(formatDecimal(cost.toStringAsFixed(_costDecimals))),
        ),
      if (preview.sample.length < (visibleCount ?? 0)) RecurringHint(strings.newestShown),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    final sample = _preview?.sample ?? const <RuleMatch>[];
    final isLoaded = _preview != null;

    return SheetBody(
      title: widget.title,
      footer: widget.runExplanation == null
          ? null
          : SheetButtons(
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(AppLocalizations.of(context).commonCancel),
                ),
                FilledButton(
                  onPressed: isLoaded ? () => Navigator.of(context).pop(true) : null,
                  child: Text(strings.run),
                ),
              ],
            ),
      slivers: [
        if (sample.isNotEmpty)
          SheetRows(
            count: sample.length,
            rowBuilder: (_, index) => _MatchRow(match: sample[index]),
          ),
      ],
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: SureSpacing.md,
          children: _content(strings),
        ),
      ],
    );
  }
}

class _MatchRow extends StatelessWidget {
  final RuleMatch match;

  const _MatchRow({required this.match});

  @override
  Widget build(BuildContext context) {
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final isIncome = isNegativeDecimal(match.amount);
    // As in the transaction list: money in positive, money out negative
    final shownAmount = isIncome ? absoluteDecimal(match.amount) : '-${match.amount}';
    return AmountPlacement(
      name: Text(match.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      amount: MoneyMasker.mask(
        formatDecimalMoney(shownAmount, match.currency),
        hidden: hideAmounts,
      ),
      amountStyle: SureMoney.style(
        context,
        trend: isIncome ? MoneyTrend.inflow : MoneyTrend.outflow,
        base: Theme.of(context).textTheme.titleMedium,
      ),
      builder: (_, title, amount) => ListTile(
        title: title,
        subtitle: Text(
          [localizedDate(match.date), match.accountName, match.categoryName].nonNulls.join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: amount,
      ),
    );
  }
}
