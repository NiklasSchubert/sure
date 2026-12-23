import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/budgets_provider.dart';
import '../screens/budgets_screen.dart';
import '../services/budgets_service.dart';
import '../services/connectivity_service.dart';
import 'category_change_publisher.dart';

/// The Budgets screen, loaded anew on the same month when [categoryRevision] counts up.
/// It stays alive in its tab and keeps every month it loaded.
class BudgetsTab extends StatefulWidget {
  final BudgetsService? service;
  final DateTime Function()? clock;
  final Future<String?> Function()? accessTokenLoader;

  const BudgetsTab({super.key, this.service, this.clock, this.accessTokenLoader});

  @override
  State<BudgetsTab> createState() => _BudgetsTabState();
}

class _BudgetsTabState extends State<BudgetsTab> {
  late BudgetsProvider _provider = _createProvider();

  @override
  void initState() {
    super.initState();
    categoryRevision.addListener(_startOver);
  }

  @override
  void dispose() {
    categoryRevision.removeListener(_startOver);
    _provider.dispose();
    super.dispose();
  }

  BudgetsProvider _createProvider() => BudgetsProvider(
        service: widget.service,
        clock: widget.clock,
        isOffline: () => mounted && (context.read<ConnectivityService?>()?.isOffline ?? false),
      );

  void _startOver() {
    final outdated = _provider;
    final shownMonth = outdated.month;

    final fresh = _createProvider();
    while (fresh.month.isAfter(shownMonth)) {
      fresh.previousMonth();
    }
    while (fresh.month.isBefore(shownMonth) && fresh.canGoNext) {
      fresh.nextMonth();
    }

    setState(() => _provider = fresh);
    // The screen still listens to it until it is rebuilt
    WidgetsBinding.instance.addPostFrameCallback((_) => outdated.dispose());
  }

  @override
  Widget build(BuildContext context) {
    return BudgetsScreen(
      key: ObjectKey(_provider),
      provider: _provider,
      accessTokenLoader: widget.accessTokenLoader,
    );
  }
}
