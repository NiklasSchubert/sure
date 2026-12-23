import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/accounts_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/connectivity_service.dart';
import 'bank_sync_controller.dart';
import 'bank_sync_service.dart';
import 'category_change_publisher.dart';
import 'session.dart';
import 'session_scope.dart';
import 'sync_banner_controller.dart';
import 'sync_status.dart';

/// Keeps bank data fresh while the signed-in app is in the foreground.
class BankSyncScope extends StatelessWidget {
  final Widget child;

  const BankSyncScope({super.key, required this.child});

  /// A route opened from inside the scope. Pushed routes sit beside the scope on the
  /// root navigator, not within it, so they get its providers handed over. A
  /// bottom sheet is such a route too, without them.
  static MaterialPageRoute<T> route<T>(BuildContext context, WidgetBuilder builder) {
    final bankSync = context.read<BankSyncController?>();
    final surePull = context.read<SurePullClock?>();
    final syncBanner = context.read<SyncBannerController?>();
    if (bankSync == null || surePull == null) return MaterialPageRoute<T>(builder: builder);

    return MaterialPageRoute<T>(
      builder: (_) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: bankSync),
          ChangeNotifierProvider.value(value: surePull),
          if (syncBanner != null) ChangeNotifierProvider.value(value: syncBanner),
        ],
        child: Builder(builder: builder),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SessionScope(child: _BankSync(child: child));
}

class _BankSync extends StatefulWidget {
  final Widget child;

  const _BankSync({required this.child});

  @override
  State<_BankSync> createState() => _BankSyncState();
}

class _BankSyncState extends State<_BankSync> with WidgetsBindingObserver {
  late final BankSyncController _controller;
  late final SurePullClock _surePullClock;
  late final SyncBannerController _syncBanner;
  late final AccountsProvider _accounts;
  bool _neededReload = false;

  @override
  void initState() {
    super.initState();
    _controller = BankSyncController(
      service: BankSyncService(),
      accessToken: () => context.read<AuthProvider>().getValidAccessToken(),
      refreshData: _refreshData,
      isOnline: () => context.read<ConnectivityService>().isOnline,
    );
    final transactions = context.read<TransactionsProvider>();
    _accounts = context.read<AccountsProvider>()..addListener(_onAccountsChanged);
    _surePullClock = SurePullClock(transactions.syncService);
    _syncBanner = SyncBannerController(
      sync: transactions.syncService,
      connectivity: context.read<ConnectivityService>(),
      transactions: transactions,
      accounts: _accounts,
      syncEverything: _syncEverything,
    );
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.onAppActive();
      _syncBanner.sendLeftovers();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _accounts.removeListener(_onAccountsChanged);
    _controller.dispose();
    _surePullClock.dispose();
    _syncBanner.dispose();
    super.dispose();
  }

  // The budgets failed to load along with the accounts
  void _onAccountsChanged() {
    final isBack = _neededReload && !_accounts.needsReload;
    _neededReload = _accounts.needsReload;
    if (isBack) categoryRevision.value++;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _controller.onAppActive();
        _syncBanner.catchUp();
      case AppLifecycleState.paused:
        _controller.onAppInactive();
      default:
        break;
    }
  }

  // Refreshes the offline cache rather than calling fetchTransactions, which would
  // replace the provider's list that an open account screen is showing.
  Future<void> _refreshData() async {
    final transactions = context.read<TransactionsProvider>();
    final accounts = context.read<AccountsProvider>();
    final session = Session.current;
    final token = await context.read<AuthProvider>().getValidAccessToken();
    if (token == null || session.isOver) return;

    await transactions.syncService.syncFromServer(accessToken: token);
    if (session.isOver) return;
    await accounts.fetchAccounts(accessToken: token, forceSync: true);
  }

  Future<void> _syncEverything() async {
    if (!mounted) return;
    final transactions = context.read<TransactionsProvider>();
    final accounts = context.read<AccountsProvider>();
    final session = Session.current;
    final auth = context.read<AuthProvider>();
    final token = await auth.getValidAccessToken();
    if (token == null || session.isOver) return;

    await transactions.syncTransactions(accessToken: token);
    if (session.isOver) return;
    if (transactions.error == 'unauthorized') await auth.signOutIfRefused();
    if (session.isOver) return;
    // Otherwise they are in the cache by now
    await accounts.fetchAccounts(accessToken: token, forceSync: accounts.hasLoadFailed);
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _controller),
        ChangeNotifierProvider.value(value: _surePullClock),
        ChangeNotifierProvider.value(value: _syncBanner),
      ],
      child: widget.child,
    );
  }
}
