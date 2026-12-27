import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'account_statement.dart';
import 'api/fork_api_client.dart';
import 'decimal_text.dart';
import 'list_page_parts.dart';
import 'sheet_body.dart';
import 'strings/account_statement_strings.dart';

/// How the balances of a statement compare with those of its account in Sure.
class StatementComparisonSheet extends StatefulWidget {
  final AccountStatement statement;
  final AccountStatementService service;

  const StatementComparisonSheet({super.key, required this.statement, required this.service});

  @override
  State<StatementComparisonSheet> createState() => _StatementComparisonSheetState();
}

class _StatementComparisonSheetState extends State<StatementComparisonSheet> {
  BalanceComparison? _comparison;
  ForkApiException? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final auth = context.read<AuthProvider>();
    try {
      final token = await auth.getValidAccessToken();
      if (token == null) throw const ForkApiException(401);
      final comparison =
          await widget.service.compareBalances(accessToken: token, id: widget.statement.id);
      if (mounted) setState(() => _comparison = comparison);
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AccountStatementStrings.of(context);
    final comparison = _comparison;
    final error = _error;
    return SheetBody(
      title: strings.comparisonTitle,
      children: [
        if (comparison != null)
          ..._buildChecks(comparison, strings)
        else if (error != null)
          PageMessage.failed(
            isOffline: error.isNetworkError,
            message: strings.failure(error, fallback: strings.loadFailed),
            onRetry: _load,
          )
        else
          const Center(
            child: Padding(
              padding: EdgeInsets.all(SureSpacing.huge),
              child: CircularProgressIndicator(),
            ),
          ),
      ],
    );
  }

  List<Widget> _buildChecks(BalanceComparison comparison, AccountStatementStrings strings) {
    if (comparison.checks.isEmpty) return [Text(strings.nothingToCompare)];
    return [
      for (final check in comparison.checks)
        _CheckView(check: check, currency: comparison.currency, strings: strings),
    ];
  }
}

class _CheckView extends StatelessWidget {
  final BalanceCheck check;
  final String currency;
  final AccountStatementStrings strings;

  const _CheckView({required this.check, required this.currency, required this.strings});

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    final color = check.isMatched ? palette.success : palette.destructive;
    return Padding(
      padding: const EdgeInsets.only(bottom: SureSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(strings.checkKind(check.kind), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: SureSpacing.xs),
          Row(
            children: [
              Icon(
                check.isMatched ? Icons.check_circle_outline : Icons.error_outline,
                size: 20,
                color: color,
              ),
              const SizedBox(width: SureSpacing.md),
              Expanded(
                child: Text(
                  check.isMatched ? strings.matched : strings.mismatched,
                  style: TextStyle(color: color),
                ),
              ),
            ],
          ),
          _buildAmount(context, strings.onStatement, check.statementAmount),
          _buildAmount(context, strings.inSure, check.accountAmount),
          if (!check.isMatched) _buildAmount(context, strings.difference, check.difference),
        ],
      ),
    );
  }

  Widget _buildAmount(BuildContext context, String label, String amount) => AmountPlacement(
        name: Text(label),
        amount: MoneyMasker.mask(
          formatDecimalMoney(amount, currency),
          hidden: context.watch<PrivacyProvider>().hidden,
        ),
        amountStyle: SureMoney.tabular(Theme.of(context).textTheme.bodyMedium),
        builder: (_, title, amount) => ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: title,
          trailing: amount,
        ),
      );
}
