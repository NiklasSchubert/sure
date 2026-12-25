import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/account.dart';
import '../providers/accounts_provider.dart';
import '../theme/sure_spacing.dart';
import '../widgets/account_detail_header.dart';
import '../widgets/sure_button.dart';
import 'account_entries_view.dart';
import 'account_recalculation.dart';
import 'bank_sync_scope.dart';
import 'strings/trade_strings.dart';
import 'strings/valuation_strings.dart';
import 'trades_screen.dart';
import 'valuations_screen.dart';

/// What the account screen shows above the transactions: the balance and the
/// way to its updates and trades.
class AccountOverview extends StatelessWidget {
  static const _accountTypesWithTrades = {'investment', 'crypto'};

  final Account account;
  final AccountRecalculations? recalculations;

  const AccountOverview({super.key, required this.account, this.recalculations});

  Account _latest(List<Account> accounts) {
    for (final loaded in accounts) {
      if (loaded.id == account.id) return loaded;
    }
    return account;
  }

  @override
  Widget build(BuildContext context) {
    final following = recalculations ?? AccountRecalculations.of(context);
    final latest = _latest(context.watch<AccountsProvider>().accounts);

    void open(WidgetBuilder screen) =>
        Navigator.of(context).push(BankSyncScope.route<void>(context, screen));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListenableBuilder(
          listenable: following,
          // The header loads once, so a new balance needs a new one
          builder: (_, __) => AccountDetailHeader(
            key: ValueKey(following.revisionOf(account.id)),
            account: latest,
          ),
        ),
        RecalculationNotice(
          accountId: account.id,
          recalculations: following,
          strings: ValuationStrings.of(context, account.accountType),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl),
          child: Wrap(
            spacing: SureSpacing.md,
            children: [
              SureButton(
                variant: SureButtonVariant.secondary,
                onPressed: () => open((_) => ValuationsScreen(account: latest)),
                leading: const Icon(Icons.account_balance_wallet_outlined, size: 18),
                label: ValuationStrings.of(context, account.accountType).title,
              ),
              if (_accountTypesWithTrades.contains(account.accountType))
                SureButton(
                  variant: SureButtonVariant.secondary,
                  onPressed: () => open((_) => TradesScreen(account: latest)),
                  leading: const Icon(Icons.candlestick_chart_outlined, size: 18),
                  label: TradeStrings.of(context).title,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
