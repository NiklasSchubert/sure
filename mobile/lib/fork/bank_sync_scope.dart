import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/accounts_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/connectivity_service.dart';
import 'bank_sync_controller.dart';
import 'bank_sync_service.dart';
import 'session.dart';
import 'session_scope.dart';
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
    if (bankSync == null || surePull == null) return MaterialPageRoute<T>(builder: builder);

    return MaterialPageRoute<T>(
      builder: (_) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: bankSync),
          ChangeNotifierProvider.value(value: surePull),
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

  @override
  void initState() {
    super.initState();
    _controller = BankSyncController(
      service: BankSyncService(),
      accessToken: () => context.read<AuthProvider>().getValidAccessToken(),
      refreshData: _refreshData,
      isOnline: () => context.read<ConnectivityService>().isOnline,
    );
    _surePullClock = SurePullClock(context.read<TransactionsProvider>().syncService);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _controller.onAppActive());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _surePullClock.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _controller.onAppActive();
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

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _controller),
        ChangeNotifierProvider.value(value: _surePullClock),
      ],
      child: widget.child,
    );
  }
}
