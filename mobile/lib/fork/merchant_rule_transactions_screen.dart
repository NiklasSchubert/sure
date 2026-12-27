import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/privacy_provider.dart';
import '../theme/sure_spacing.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'api/fork_api_client.dart';
import 'collapsing_page.dart';
import 'device_locale.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'merchant_rule.dart';
import 'minor_units.dart';
import 'pending_duplicate_service.dart';
import 'strings/merchant_rule_strings.dart';

/// Which transactions that are already there [rule] would change, and those it
/// has changed. Both can be done here.
class MerchantRuleTransactionsScreen extends StatefulWidget {
  final MerchantRule rule;
  final MerchantRuleService service;

  /// Called after transactions got another merchant.
  final void Function(String accessToken) onTransactionsChanged;

  const MerchantRuleTransactionsScreen({
    super.key,
    required this.rule,
    required this.service,
    required this.onTransactionsChanged,
  });

  @override
  State<MerchantRuleTransactionsScreen> createState() => _MerchantRuleTransactionsScreenState();
}

class _MerchantRuleTransactionsScreenState extends State<MerchantRuleTransactionsScreen>
    with ServerScreen {
  /// Null until loaded once.
  MerchantRulePreview? _preview;
  ForkApiException? _loadError;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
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
    try {
      final preview = await widget.service.preview(accessToken: token, id: widget.rule.id);
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _loadError = null;
      });
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  Future<void> _change(
    Future<int> Function(String token) write,
    String Function(int count) describe,
  ) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final strings = MerchantRuleStrings.of(context);
    final token = await accessToken();
    try {
      if (token == null) return;
      final count = await write(token);
      widget.onTransactionsChanged(token);
      showMessage(describe(count));
      if (mounted) await _load(token);
    } on ForkApiException catch (e) {
      showError(strings.failure(e));
      if (e.mayHaveSucceeded && token != null) widget.onTransactionsChanged(token);
      if (mounted && token != null && !e.wasNeverSent) await _load(token);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _apply() => _change(
        (token) => widget.service.apply(accessToken: token, id: widget.rule.id),
        MerchantRuleStrings.of(context).changed,
      );

  Future<void> _undo(int count) async {
    final strings = MerchantRuleStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.changeBackQuestion,
      explanation: strings.changeBackExplanation,
      action: strings.changeBack(count),
    );
    if (!confirmed || !mounted) return;
    await _change(
      (token) => widget.service.undo(accessToken: token, id: widget.rule.id),
      strings.changedBack,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = MerchantRuleStrings.of(context);
    final preview = _preview;
    final error = _loadError;
    final canApply = preview != null && error == null && preview.matchingCount > 0;
    return CollapsingPage(
      title: strings.existingTransactions,
      belowHeader: _isBusy ? const LinearProgressIndicator() : null,
      onRefresh: preview == null ? null : _refresh,
      bottomBar: canApply
          ? Padding(
              padding: const EdgeInsets.all(SureSpacing.xl),
              child: FilledButton(
                onPressed: _isBusy ? null : _apply,
                child: Text(strings.change(preview.matchingCount)),
              ),
            )
          : null,
      slivers: switch (preview) {
        final preview? => _buildPreview(strings, preview),
        null when error != null => [
            PageFill(
              child: PageMessage.failed(
                isOffline: error.isNetworkError,
                message: strings.failure(error, fallback: strings.loadFailed),
                onRetry: _refresh,
              ),
            ),
          ],
        null => const [PageFill(child: CircularProgressIndicator())],
      },
    );
  }

  List<Widget> _buildPreview(MerchantRuleStrings strings, MerchantRulePreview preview) {
    final error = _loadError;
    final shownCount = preview.transactions.length;
    final matching = [
      strings.matching(preview.matchingCount, widget.rule.merchant.name),
      if (preview.matchingCount > shownCount) strings.shownOf(shownCount),
    ].join(' ');
    return [
      PageList(
        children: [
          if (error != null)
            PageNotice(
              icon: Icons.cloud_off,
              text: strings.failure(error, fallback: strings.loadFailed),
              onRetry: _refresh,
            ),
          PageNotice(
            icon: Icons.rule,
            text: '${strings.description(widget.rule)} → ${widget.rule.merchant.name}',
          ),
          if (preview.matchedCount > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(SureSpacing.xl, SureSpacing.xl, SureSpacing.xl, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(strings.matched(preview.matchedCount)),
                  const SizedBox(height: SureSpacing.md),
                  OutlinedButton(
                    onPressed: _isBusy || error != null ? null : () => _undo(preview.matchedCount),
                    child: Text(strings.changeBack(preview.matchedCount)),
                  ),
                ],
              ),
            ),
          if (preview.matchingCount == 0)
            PageMessage(icon: Icons.check_circle_outline, title: strings.nothingToChange)
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(SureSpacing.xl, SureSpacing.xl, SureSpacing.xl, 0),
              child: Text(matching),
            ),
        ],
      ),
      RowSection.builder(
        rowCount: shownCount,
        rowBuilder: (_, index) {
          final (:transaction, :merchantName) = preview.transactions[index];
          return _TransactionRow(
            transaction: transaction,
            merchantName: merchantName ?? strings.noMerchant,
          );
        },
      ),
      const PageEndGap(),
    ];
  }
}

class _TransactionRow extends StatelessWidget {
  final MergeSide transaction;
  final String merchantName;

  const _TransactionRow({required this.transaction, required this.merchantName});

  @override
  Widget build(BuildContext context) {
    final hidesAmounts = context.watch<PrivacyProvider>().hidden;
    // The server counts money going out as positive
    final amount = formatMinorUnits(-transaction.amountCents, transaction.currency);
    final date = DateTime.tryParse(transaction.date);
    final shownDate = date == null ? transaction.date : DateFormat.yMMMd(deviceLocale).format(date);
    return AmountPlacement(
      name: Text(transaction.name),
      amount: MoneyMasker.mask(amount, hidden: hidesAmounts),
      amountStyle: SureMoney.tabular(Theme.of(context).textTheme.bodyMedium),
      builder: (_, title, amount) => ListTile(
        title: title,
        subtitle: Text('$merchantName\n$shownDate'),
        trailing: amount,
      ),
    );
  }
}
