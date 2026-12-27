import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/account.dart';
import '../providers/auth_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import 'account_manage_screen.dart';
import 'account_manage_service.dart';
import 'account_order.dart';
import 'account_pages.dart';
import 'account_recalculation.dart';
import 'api/fork_api_client.dart';
import 'app_look.dart';
import 'bank_sync_scope.dart';
import 'collapsing_page.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'server_page.dart';
import 'strings/managed_account_strings.dart';
import 'strings/upstream_texts.dart';

/// Above the accounts of the dashboard: adding one, and managing all of them.
class AccountsHeader extends StatefulWidget {
  const AccountsHeader({super.key});

  @override
  State<AccountsHeader> createState() => _AccountsHeaderState();
}

class _AccountsHeaderState extends State<AccountsHeader> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadOrder());
  }

  Future<void> _loadOrder() async {
    final auth = context.read<AuthProvider>();
    final order = AccountOrder.instance;
    await order.load();
    final accessToken = await auth.getValidAccessToken();
    if (accessToken == null) return;
    await order.refresh(() => AccountManageService().fetchOrder(accessToken: accessToken));
  }

  @override
  Widget build(BuildContext context) {
    final strings = ManagedAccountStrings.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: SureSpacing.xl, right: SureSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(strings.accounts, style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
          IconButton(
            tooltip: strings.manageAccounts,
            icon: const Icon(Icons.tune),
            onPressed: () => _openAccountsManagement(context),
          ),
          IconButton(
            tooltip: strings.addAccount,
            icon: const Icon(Icons.add),
            onPressed: () => openAccountCreation(context),
          ),
        ],
      ),
    );
  }
}

/// What a dashboard without accounts offers. All of them can be disabled.
class NoAccountsActions extends StatelessWidget {
  const NoAccountsActions({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = ManagedAccountStrings.of(context);
    return Column(
      spacing: SureSpacing.md,
      children: [
        FilledButton.icon(
          onPressed: () => openAccountCreation(context),
          icon: const Icon(Icons.add),
          label: Text(strings.addAccount),
        ),
        TextButton(
          onPressed: () => _openAccountsManagement(context),
          child: Text(strings.manageAccounts),
        ),
      ],
    );
  }
}

Future<void> _openAccountsManagement(BuildContext context) => Navigator.of(context)
    .push(BankSyncScope.route<void>(context, (_) => const AccountsManageScreen()));

/// All accounts by type, also the disabled ones, to be put in order or opened.
class AccountsManageScreen extends StatelessWidget {
  final AccountManageService? service;

  const AccountsManageScreen({super.key, this.service});

  @override
  Widget build(BuildContext context) {
    final service = this.service ?? AccountManageService();
    final strings = ManagedAccountStrings.of(context);
    return ServerPage<({List<Account> accounts, bool isOrderManual})>(
      title: strings.manageAccounts,
      load: (accessToken) async {
        final accounts = await service.fetchAll(accessToken: accessToken);
        final order = await service.fetchOrder(accessToken: accessToken);
        await AccountOrder.instance.replace(order);
        return (accounts: accounts, isOrderManual: order.isManual);
      },
      failure: strings.failure,
      builder: (_, loaded, reload) => _AccountGroups(
        accounts: loaded.accounts,
        isOrderManual: loaded.isOrderManual,
        service: service,
        reload: reload,
      ),
    );
  }
}

class _AccountGroups extends StatefulWidget {
  final List<Account> accounts;

  /// Whether the web shows the user's own order too.
  final bool isOrderManual;
  final AccountManageService service;
  final Future<void> Function() reload;

  const _AccountGroups({
    required this.accounts,
    required this.isOrderManual,
    required this.service,
    required this.reload,
  });

  @override
  State<_AccountGroups> createState() => _AccountGroupsState();
}

class _AccountGroupsState extends State<_AccountGroups> with ServerScreen {
  late Map<String, List<Account>> _groups = _groupedInOrder();
  late bool _isOrderManual = widget.isOrderManual;
  int _runningSaves = 0;

  @override
  void didUpdateWidget(_AccountGroups oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.accounts == widget.accounts) return;
    _groups = _groupedInOrder();
    _isOrderManual = widget.isOrderManual;
  }

  Map<String, List<Account>> _groupedInOrder() {
    final order = AccountOrder.instance;
    int compare(Account one, Account other) =>
        order.compare(one, other) ?? one.name.toLowerCase().compareTo(other.name.toLowerCase());

    final assetsFirst = [
      ...widget.accounts.where((account) => !account.isLiability),
      ...widget.accounts.where((account) => account.isLiability),
    ];
    final groups = <String, List<Account>>{};
    for (final account in assetsFirst) {
      (groups[account.accountType] ??= []).add(account);
    }
    return groups.map((type, accounts) => MapEntry(type, accounts..sort(compare)));
  }

  Future<bool> _mayReplaceOrder() async {
    if (_isOrderManual) return true;
    final strings = ManagedAccountStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.ownOrderQuestion,
      explanation: strings.ownOrderExplanation,
      action: strings.useOwnOrder,
    );
    return confirmed && mounted;
  }

  Future<void> _move(String type, int from, int to) async {
    if (from == to || !await _mayReplaceOrder()) return;
    if (!mounted) return;

    final before = _groups;
    final accounts = [...before[type] ?? const <Account>[]];
    accounts.insert(to, accounts.removeAt(from));
    setState(() {
      _groups = {...before, type: accounts};
      _runningSaves++;
    });

    final strings = ManagedAccountStrings.of(context);
    final order = AccountOrder.instance;
    var isSaved = false;
    try {
      final token = await accessToken();
      if (token == null) return;
      final saved = await widget.service.saveOrder(
        accessToken: token,
        accountType: type,
        accountIds: [for (final account in accounts) account.id],
      );
      await order.replace(saved);
      isSaved = true;
      _isOrderManual = saved.isManual;
    } on UnconfirmedWriteException {
      showError(strings.unconfirmed);
    } on ForkApiException catch (e) {
      showError(e.statusCode == 404 ? strings.failure(e) : strings.orderNotSaved);
    } finally {
      if (mounted) {
        setState(() {
          _runningSaves--;
          if (!isSaved) _groups = before;
        });
      }
    }
  }

  Future<void> _open(Account account) async {
    await openAccountManagement(context, account.id);
    if (mounted) await widget.reload();
  }

  Future<void> _add() async {
    await openAccountCreation(context);
    if (mounted) await widget.reload();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ManagedAccountStrings.of(context);
    final isSaving = _runningSaves > 0;
    return CollapsingPage(
      title: strings.manageAccounts,
      belowHeader: isSaving ? const LinearProgressIndicator() : null,
      onRefresh: isSaving ? null : widget.reload,
      floatingActionButton: PageActionButton(
        icon: Icons.add,
        label: strings.addAccount,
        onPressed: _add,
      ),
      slivers: [
        if (_groups.isEmpty)
          PageFill(
            child: PageMessage(
              icon: Icons.account_balance_wallet_outlined,
              title: strings.noAccounts,
            ),
          )
        else
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl),
              child: Text(strings.orderHint),
            ),
          ),
        for (final MapEntry(key: type, value: accounts) in _groups.entries)
          _buildGroup(type, accounts, strings, isSaving: isSaving),
      ],
    );
  }

  Widget _buildGroup(
    String type,
    List<Account> accounts,
    ManagedAccountStrings strings, {
    required bool isSaving,
  }) {
    return SliverPadding(
      key: ValueKey(type),
      padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: SectionTitle(translated(context, accounts.first.displayAccountType)),
          ),
          SliverReorderableList(
            itemCount: accounts.length,
            // The place is counted with the account still at its old one
            onReorder: (from, to) => _move(type, from, to > from ? to - 1 : to),
            itemBuilder: (_, index) {
              final account = accounts[index];
              return Padding(
                key: ValueKey(account.id),
                padding: const EdgeInsets.only(bottom: SureSpacing.xs),
                child: _buildRow(
                  account,
                  index,
                  strings,
                  canMove: accounts.length > 1 && !isSaving,
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildRow(
    Account account,
    int index,
    ManagedAccountStrings strings, {
    required bool canMove,
  }) {
    final state = switch (account.status) {
      'disabled' => strings.disabled,
      'draft' => strings.setupIncomplete,
      _ => null,
    };
    return Material(
      color: SureColors.of(context).palette.container,
      borderRadius: AppRadii.controlBorder,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(accountTypeIcon(account.accountType)),
        title: Text(account.name),
        subtitle: state == null ? null : Text(state),
        onTap: () => _open(account),
        trailing: canMove
            ? ReorderableDragStartListener(
                index: index,
                child: const SizedBox.square(
                  dimension: kMinInteractiveDimension,
                  child: Icon(Icons.drag_handle),
                ),
              )
            : null,
      ),
    );
  }
}
