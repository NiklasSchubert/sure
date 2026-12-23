import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../theme/sure_colors.dart';
import 'account_recalculation.dart';
import 'busy.dart';
import 'strings/transfer_strings.dart';

/// Says that some of the balances beside it may be old. Empty otherwise.
class BalanceStateHint extends StatelessWidget {
  final AccountRecalculations? recalculations;

  const BalanceStateHint({super.key, this.recalculations});

  Future<void> _recalculate(
    BuildContext context,
    AccountRecalculations following,
    Set<String> accountIds,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final strings = TransferStrings.of(context);
    final accessToken = await context.read<AuthProvider>().getValidAccessToken();
    if (accessToken == null) {
      messenger.showSnackBar(SnackBar(content: Text(strings.signInAgain)));
      return;
    }
    await following.recalculate(accessToken: accessToken, accountIds: accountIds);
    final hasFailed =
        accountIds.any((id) => following.stateOf(id) == RecalculationState.overdue);
    if (hasFailed) messenger.showSnackBar(SnackBar(content: Text(strings.recalculateFailed)));
  }

  @override
  Widget build(BuildContext context) {
    final following = recalculations ?? AccountRecalculations.maybeOf(context);
    if (following == null) return const SizedBox.shrink();

    final strings = TransferStrings.of(context);
    return ListenableBuilder(
      listenable: following,
      builder: (context, _) {
        final unsettledIds = following.unsettledAccountIds;
        if (unsettledIds.isEmpty) return const SizedBox.shrink();

        final overdueIds = unsettledIds
            .where((id) => following.stateOf(id) == RecalculationState.overdue)
            .toSet();
        final isOverdue = overdueIds.isNotEmpty;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                isOverdue ? strings.balancesOverdue : strings.balancesRecalculating,
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: SureColors.of(context).palette.warning),
              ),
              if (isOverdue)
                BusyAction(
                  action: () => _recalculate(context, following, overdueIds),
                  builder: (_, recalculate) => TextButton(
                    onPressed: recalculate,
                    child: BusyLabel(strings.recalculate, isBusy: recalculate == null),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
