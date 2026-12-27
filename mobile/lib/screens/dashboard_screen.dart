import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../fork/account_order.dart';
import '../fork/accounts_manage_screen.dart';
import '../fork/app_look.dart';
import '../fork/decimal_text.dart';
import '../fork/minor_units.dart';
import '../fork/strings/managed_account_strings.dart';
import '../fork/strings/unreachable_strings.dart';
import '../fork/strings/upstream_texts.dart';
import '../models/account.dart';
import '../providers/auth_provider.dart';
import '../providers/accounts_provider.dart';
import '../services/preferences_service.dart';
import '../widgets/account_card.dart';
import '../widgets/net_worth_card.dart';
import '../widgets/currency_filter.dart';
import '../widgets/sure_button.dart';
import '../widgets/sure_icon.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../theme/sure_tokens.dart';
import '../theme/sure_typography.dart';
import '../fork/new_transaction_sheet.dart';
import '../fork/balance_state_hint.dart';
import '../fork/bank_sync_scope.dart';
import '../fork/collapsing_page.dart';
import '../fork/insights_dashboard_card.dart';
import '../fork/sync_banner.dart';
import '../fork/sync_banner_controller.dart';
import '../fork/tab_actions.dart';
import '../fork/transactions_tab_screen.dart';
import '../l10n/app_localizations.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  DashboardScreenState createState() => DashboardScreenState();
}

class DashboardScreenState extends State<DashboardScreen> {
  // Filter state
  AccountFilter _accountFilter = AccountFilter.all;
  Set<String> _selectedCurrencies = {};

  // Group by type state
  bool _groupByType = false;
  final Set<String> _collapsedGroups = {};

  final _accountOrder = AccountOrder.instance; // fork

  void _onOrderChanged() => setState(() {}); // fork

  @override
  void dispose() {
    _accountOrder.removeListener(_onOrderChanged); // fork
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _accountOrder.addListener(_onOrderChanged); // fork
    _loadAccounts();
    _loadPreferences();
  }

  Future<void> _loadAccounts() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final accountsProvider = Provider.of<AccountsProvider>(context, listen: false);
    
    final accessToken = await authProvider.getValidAccessToken();
    if (accessToken == null) {
      // Token is invalid, redirect to login
      await authProvider.logout();
      return;
    }

    await accountsProvider.fetchAccounts(accessToken: accessToken);
    
    // Check if unauthorized
    if (accountsProvider.errorMessage == 'unauthorized') {
      await authProvider.signOutIfRefused();
    }
  }

  Future<void> _loadPreferences() async {
    final groupByType = await PreferencesService.instance.getGroupByType();
    if (mounted) {
      setState(() {
        _groupByType = groupByType;
      });
    }
  }

  void reloadPreferences() {
    _loadPreferences();
  }

  Future<void> _handleRefresh() async {
    await _performManualSync();
  }

  // fork: the banner under the header says how it goes
  Future<void> _performManualSync() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final accountsProvider = Provider.of<AccountsProvider>(context, listen: false);
    await context.read<SyncBannerController>().syncNow();
    if (accountsProvider.errorMessage == 'unauthorized') {
      await authProvider.signOutIfRefused();
    }
  }

  // fork: in the phone's format
  String _formatAmount(String currency, double amount) {
    final isSmallAmount = amount.abs() < 1 && amount != 0;
    return formatMajorUnits(amount, currency, decimals: isSmallAmount ? 4 : 0);
  }

  Set<String> _getAllCurrencies(AccountsProvider accountsProvider) {
    final currencies = <String>{};
    for (var account in accountsProvider.accounts) {
      currencies.add(account.currency);
    }
    return currencies;
  }

  List<Account> _getFilteredAccounts(AccountsProvider accountsProvider) {
    var accounts = accountsProvider.accounts.toList();

    // Filter by account type
    switch (_accountFilter) {
      case AccountFilter.assets:
        accounts = accounts.where((a) => a.isAsset).toList();
        break;
      case AccountFilter.liabilities:
        accounts = accounts.where((a) => a.isLiability).toList();
        break;
      case AccountFilter.all:
        // Show all accounts (assets and liabilities)
        accounts = accounts.where((a) => a.isAsset || a.isLiability).toList();
        break;
    }

    // Filter by currency if any selected
    if (_selectedCurrencies.isNotEmpty) {
      accounts = accounts.where((a) => _selectedCurrencies.contains(a.currency)).toList();
    }

    return accounts;
  }

  Future<void> _handleAccountTap(Account account) async {
    final result = await showNewTransactionSheet(context, account);

    // Refresh accounts if transaction was created successfully
    if (result && mounted) {
      await _loadAccounts();
    }
  }

  Future<void> _handleAccountSwipe(Account account) async {
    await Navigator.push(
      context,
      BankSyncScope.route(
        context,
        (context) => TransactionsTabScreen(account: account),
      ),
    );

    // Refresh accounts when returning from transaction list
    if (mounted) {
      await _loadAccounts();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final palette = SureColors.of(context).palette;

    return Consumer2<AuthProvider, AccountsProvider>(
      builder: (context, authProvider, accountsProvider, _) => CollapsingPage(
        title: l.navHome,
        actions: const [TabActions()],
        belowHeader: const Column(children: [SyncBanner(), BalanceStateHint()]),
        onRefresh: _handleRefresh,
        slivers: _buildContent(l, palette, accountsProvider),
      ),
    );
  }

  List<Widget> _buildContent(
    AppLocalizations l,
    SureTokenPalette palette,
    AccountsProvider accountsProvider,
  ) {
          // Show loading state during initialization or when loading
          if (accountsProvider.isInitializing || accountsProvider.isLoading) {
            return const [PageFill(child: CircularProgressIndicator())];
          }

          // Show error state
          if (accountsProvider.errorMessage != null) {
            return [PageFill(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SureIcon(
                      SureIcons.circleAlert,
                      size: 64,
                      color: palette.destructive,
                    ),
                    const SizedBox(height: SureSpacing.xl),
                    Text(
                      l.dashboardErrorLoadingAccounts,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: SureSpacing.md),
                    Text(
                      accountsProvider.errorMessage == 'unauthorized'
                          ? UnreachableStrings.of(context).serverUnreachable
                          : translated(context, accountsProvider.errorMessage!),
                      style: TextStyle(color: palette.textSecondary),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: SureSpacing.xxxl),
                    SureButton(
                      label: l.commonTryAgain,
                      onPressed: _handleRefresh,
                      leading: const SureIcon(SureIcons.refresh, size: 18),
                    ),
                  ],
                ),
              ),
            )];
          }

          // Show empty state
          if (accountsProvider.accounts.isEmpty) {
            return [PageFill(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SureIcon(
                      SureIcons.wallet,
                      size: 64,
                      color: palette.textSubdued,
                    ),
                    const SizedBox(height: SureSpacing.xl),
                    Text(
                      l.dashboardNoAccounts,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: SureSpacing.md),
                    Text(
                      ManagedAccountStrings.of(context).noAccountsHint, // fork
                      style: TextStyle(color: palette.textSecondary),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: SureSpacing.xxxl),
                    const NoAccountsActions(), // fork
                    const SizedBox(height: SureSpacing.md),
                    SureButton(
                      label: l.commonRefresh,
                      onPressed: _handleRefresh,
                      leading: const SureIcon(SureIcons.refresh, size: 18),
                    ),
                  ],
                ),
              ),
            )];
          }

          // Show accounts list
          return [
                // Net Worth Card with Asset/Liability filter
                SliverToBoxAdapter(
                  child: NetWorthCard(
                    assetTotalsByCurrency: accountsProvider.assetTotalsByCurrency,
                    liabilityTotalsByCurrency: accountsProvider.liabilityTotalsByCurrency,
                    currentFilter: _accountFilter,
                    onFilterChanged: (filter) {
                      setState(() {
                        _accountFilter = filter;
                      });
                    },
                    formatAmount: _formatAmount,
                    netWorthFormatted: inPhoneFormatOrNull(
                        accountsProvider.netWorthFormatted, accountsProvider.familyCurrency),
                    isStale: accountsProvider.isBalanceSheetStale,
                  ),
                ),

                const SliverToBoxAdapter(child: InsightsDashboardCard()),

                // Currency filter
                SliverToBoxAdapter(
                  child: CurrencyFilter(
                    availableCurrencies: _getAllCurrencies(accountsProvider),
                    selectedCurrencies: _selectedCurrencies,
                    onSelectionChanged: (currencies) {
                      setState(() {
                        _selectedCurrencies = currencies;
                      });
                    },
                  ),
                ),

                // Spacing
                const SliverToBoxAdapter(
                  child: SizedBox(height: 8),
                ),

                const SliverToBoxAdapter(child: AccountsHeader()), // fork

                // Filtered accounts section
                ..._buildFilteredAccountsSection(accountsProvider),

                // Bottom padding
                const SliverToBoxAdapter(
                  child: SizedBox(height: 24),
                ),
          ];
  }

  List<Widget> _buildFilteredAccountsSection(AccountsProvider accountsProvider) {
    final filteredAccounts = _getFilteredAccounts(accountsProvider);
    final l = AppLocalizations.of(context);

    final palette = SureColors.of(context).palette;

    if (filteredAccounts.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(SureSpacing.huge),
              child: Column(
                children: [
                  SureIcon(
                    SureIcons.wallet,
                    size: 48,
                    color: palette.textSubdued,
                  ),
                  const SizedBox(height: SureSpacing.xl),
                  Text(
                    l.dashboardFilterEmpty,
                    style: TextStyle(
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    // Sort accounts: by type, then currency, then balance
    filteredAccounts.sort((a, b) {
      if (a.isAsset && !b.isAsset) return -1;
      if (!a.isAsset && b.isAsset) return 1;
      int typeComparison = a.accountType.compareTo(b.accountType);
      if (typeComparison != 0) return typeComparison;
      final ownComparison = _accountOrder.compare(a, b); // fork
      if (ownComparison != null) return ownComparison;
      int currencyComparison = a.currency.compareTo(b.currency);
      if (currencyComparison != 0) return currencyComparison;
      return b.balanceAsDouble.compareTo(a.balanceAsDouble);
    });

    if (_groupByType) {
      return _buildGroupedAccountsList(filteredAccounts);
    }

    return _buildFlatAccountsList(filteredAccounts);
  }

  List<Widget> _buildFlatAccountsList(List<Account> accounts) {
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final account = accounts[index];
              return AccountCard(
                account: account,
                onTap: () => _handleAccountTap(account),
                onSwipe: () => _handleAccountSwipe(account),
              );
            },
            childCount: accounts.length,
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildGroupedAccountsList(List<Account> accounts) {
    // Group accounts by accountType
    final groups = <String, List<Account>>{};
    for (final account in accounts) {
      groups.putIfAbsent(account.accountType, () => []).add(account);
    }

    final slivers = <Widget>[];
    for (final entry in groups.entries) {
      final accountType = entry.key;
      final groupAccounts = entry.value;
      final isCollapsed = _collapsedGroups.contains(accountType);

      // Use first account to get display name and icon
      final displayName = translated(context, groupAccounts.first.displayAccountType);

      slivers.add(
        SliverToBoxAdapter(
          child: _CollapsibleTypeHeader(
            title: displayName,
            count: groupAccounts.length,
            accountType: accountType,
            isCollapsed: isCollapsed,
            onToggle: () {
              setState(() {
                if (isCollapsed) {
                  _collapsedGroups.remove(accountType);
                } else {
                  _collapsedGroups.add(accountType);
                }
              });
            },
          ),
        ),
      );

      if (!isCollapsed) {
        slivers.add(
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final account = groupAccounts[index];
                  return AccountCard(
                    account: account,
                    onTap: () => _handleAccountTap(account),
                    onSwipe: () => _handleAccountSwipe(account),
                  );
                },
                childCount: groupAccounts.length,
              ),
            ),
          ),
        );
      }
    }

    return slivers;
  }
}

class _CollapsibleTypeHeader extends StatelessWidget {
  final String title;
  final int count;
  final String accountType;
  final bool isCollapsed;
  final VoidCallback onToggle;

  const _CollapsibleTypeHeader({
    required this.title,
    required this.count,
    required this.accountType,
    required this.isCollapsed,
    required this.onToggle,
  });

  String _getTypeIconName() {
    switch (accountType) {
      case 'depository':
        return SureIcons.landmark;
      case 'credit_card':
        return SureIcons.creditCard;
      case 'investment':
        return SureIcons.trendingUp;
      case 'loan':
        return SureIcons.receipt;
      case 'property':
        return SureIcons.house;
      case 'vehicle':
        return SureIcons.car;
      case 'crypto':
        return SureIcons.bitcoin;
      case 'other_asset':
        return SureIcons.shapes;
      case 'other_liability':
        return SureIcons.handCoins;
      default:
        return SureIcons.wallet;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;

    return InkWell(
      onTap: onToggle,
      borderRadius: AppRadii.cardBorder,
      child: Container(
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        padding: const EdgeInsets.fromLTRB(
            SureSpacing.xl, SureSpacing.xl, SureSpacing.xl, SureSpacing.md),
        child: Row(
          children: [
            SureIcon(
              _getTypeIconName(),
              size: 18,
              color: palette.textSubdued,
            ),
            const SizedBox(width: SureSpacing.lg),
            Text(
              title,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: SureTokens.weightMedium,
                  ),
            ),
            const SizedBox(width: SureSpacing.md),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(
                color: palette.surfaceInset,
                borderRadius: AppRadii.controlBorder,
              ),
              child: Text(
                count.toString(),
                style: TextStyle(
                  color: palette.textSecondary,
                  fontWeight: SureTokens.weightMedium,
                  fontSize: SureTypography.xs,
                ),
              ),
            ),
            const Spacer(),
            SureIcon(
              isCollapsed ? SureIcons.chevronDown : SureIcons.chevronUp,
              size: SureIconSize.md,
              color: palette.textSubdued,
            ),
          ],
        ),
      ),
    );
  }
}
