import 'package:flutter/material.dart';

import 'account_change_publisher.dart';
import 'account_form_screen.dart';
import 'account_manage_service.dart';
import 'account_recalculation.dart';
import 'bank_sync_scope.dart';
import 'collapsing_page.dart';
import 'list_page_parts.dart';
import 'managed_account.dart';
import 'server_page.dart';
import 'strings/managed_account_strings.dart';

/// The icon of a type of account.
IconData accountTypeIcon(String accountType) => switch (accountType) {
      'depository' => Icons.account_balance_outlined,
      'credit_card' => Icons.credit_card,
      'investment' => Icons.trending_up,
      'loan' => Icons.receipt_outlined,
      'property' => Icons.home_outlined,
      'vehicle' => Icons.directions_car_outlined,
      'crypto' => Icons.currency_bitcoin,
      'other_asset' => Icons.category_outlined,
      'other_liability' => Icons.handshake_outlined,
      _ => Icons.account_balance_wallet_outlined,
    };

Future<void> openAccountCreation(BuildContext context) => Navigator.of(context)
    .push(BankSyncScope.route<void>(context, (_) => const AccountTypesScreen()));

/// The kinds of account that can be added. The form of the chosen one follows.
class AccountTypesScreen extends StatelessWidget {
  final AccountManageService? service;

  const AccountTypesScreen({super.key, this.service});

  @override
  Widget build(BuildContext context) {
    final service = this.service ?? AccountManageService();
    final strings = ManagedAccountStrings.of(context);
    return ServerPage<AccountFormOptions>(
      title: strings.addAccount,
      load: (accessToken) => service.fetchFormOptions(accessToken: accessToken),
      failure: strings.failure,
      builder: (context, options, _) => CollapsingPage(
        title: strings.addAccount,
        slivers: [
          _buildGroup(context, strings.assets, options, service, areLiabilities: false),
          _buildGroup(context, strings.debts, options, service, areLiabilities: true),
          const PageEndGap(),
        ],
      ),
    );
  }

  Widget _buildGroup(
    BuildContext context,
    String title,
    AccountFormOptions options,
    AccountManageService service, {
    required bool areLiabilities,
  }) =>
      RowSection(
        title: title,
        rows: [
          for (final option in options.types)
            if (option.isLiability == areLiabilities)
              ListTile(
                leading: RowIcon(accountTypeIcon(option.type)),
                title: Text(option.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openForm(context, option.type, options, service),
              ),
        ],
      );

  void _openForm(
    BuildContext context,
    String accountType,
    AccountFormOptions options,
    AccountManageService service,
  ) {
    final navigator = Navigator.of(context);
    final ownRoute = ModalRoute.of(context);
    navigator.push(
      BankSyncScope.route<void>(
        context,
        (context) => AccountFormScreen(
          accountType: accountType,
          options: options,
          service: service,
          recalculations: AccountRecalculations.of(context),
          publisher: AccountChangePublisher.of(context),
          // The form closes itself, and there is nothing left to choose here
          onCreated: () {
            if (ownRoute != null && ownRoute.isActive) navigator.removeRoute(ownRoute);
          },
        ),
      ),
    );
  }
}

/// Loads what the form of the account [accountId] needs, and shows it.
class AccountEditScreen extends StatelessWidget {
  final String accountId;
  final AccountManageService? service;

  const AccountEditScreen({super.key, required this.accountId, this.service});

  @override
  Widget build(BuildContext context) {
    final service = this.service ?? AccountManageService();
    final strings = ManagedAccountStrings.of(context);
    return ServerPage<({ManagedAccount account, AccountFormOptions options})>(
      title: strings.editAccount,
      load: (accessToken) async {
        final account = await service.fetch(accessToken: accessToken, id: accountId);
        final options = await service.fetchFormOptions(accessToken: accessToken);
        return (account: account, options: options);
      },
      failure: strings.failure,
      builder: (context, loaded, _) {
        if (!loaded.account.canEdit) {
          return CollapsingPage(
            title: strings.editAccount,
            slivers: [PageFill(child: PageMessage(icon: Icons.lock_outline, title: strings.readOnly))],
          );
        }
        return AccountFormScreen(
          accountType: loaded.account.account.accountType,
          account: loaded.account,
          options: loaded.options,
          service: service,
          recalculations: AccountRecalculations.of(context),
          publisher: AccountChangePublisher.of(context),
        );
      },
    );
  }
}
