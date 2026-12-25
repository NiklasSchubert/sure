import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../fork/budget_widget_launch.dart';
import '../fork/budgets_tab.dart';
import '../fork/enable_ai_dialog.dart';
import '../fork/sync_banner.dart';
import '../fork/tab_actions.dart';
import '../fork/strings/transaction_strings.dart';
import '../fork/transactions_tab_screen.dart';
import 'chat_list_screen.dart';
import 'dashboard_screen.dart';
import 'intro_screen.dart';
import 'more_screen.dart';
import 'settings_screen.dart';
import '../l10n/app_localizations.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  // fork: where the Budgets tab sits outside the intro layout
  static const _budgetsIndex = 2;

  int _currentIndex = 0;
  // fork: the settings lie over the tabs, which wait behind them
  bool _isSettingsOpen = false;
  final _dashboardKey = GlobalKey<DashboardScreenState>();
  StreamSubscription<Uri?>? _budgetWidgetLaunches;

  @override
  void initState() {
    super.initState();
    _budgetWidgetLaunches = listenForBudgetWidgetLaunch(_openBudgets);
  }

  @override
  void dispose() {
    _budgetWidgetLaunches?.cancel();
    super.dispose();
  }

  void _openBudgets() {
    if (!mounted || context.read<AuthProvider>().isIntroLayout) return;
    setState(() {
      _currentIndex = _budgetsIndex;
      _isSettingsOpen = false;
    });
  }

  List<Widget> _buildScreens(bool introLayout, VoidCallback? onStartChat) {
    final screens = <Widget>[];

    if (!introLayout) {
      // fork: Cashew-style tabs; the assistant moves into More
      screens.add(DashboardScreen(key: _dashboardKey));
      screens.add(const TransactionsTabScreen());
      screens.add(const BudgetsTab());
      screens.add(MoreScreen(onOpenAssistant: _openAssistant));
    }

    if (introLayout) {
      screens.add(_introTab(IntroScreen(onStartChat: onStartChat)));
      screens.add(const ChatListScreen());
    }

    screens.add(SettingsScreen(onBack: _closeSettings));

    return screens;
  }

  Future<void> _handleDestinationSelected(
    int index,
    AuthProvider authProvider,
    bool introLayout,
  ) async {
    const chatIndex = 1;

    if (introLayout && index == chatIndex && !authProvider.aiEnabled) {
      final enabled = await askToEnableAi(context);
      if (!enabled) {
        return;
      }
    }

    if (mounted) {
      setState(() {
        _currentIndex = index;
        _isSettingsOpen = false;
      });

      if (!introLayout && index == 0) {
        _dashboardKey.currentState?.reloadPreferences();
      }
    }
  }

  void _openSettings() => setState(() => _isSettingsOpen = true);

  void _closeSettings() {
    setState(() => _isSettingsOpen = false);
    _dashboardKey.currentState?.reloadPreferences();
  }

  List<NavigationDestination> _buildDestinations(bool introLayout, AppLocalizations l) {
    final destinations = <NavigationDestination>[];

    if (!introLayout) {
      destinations.add(
        NavigationDestination(
          icon: const Icon(Icons.home_outlined),
          selectedIcon: const Icon(Icons.home),
          label: l.navHome,
        ),
      );
    }

    if (introLayout) {
      destinations.add(
        NavigationDestination(
          icon: const Icon(Icons.auto_awesome_outlined),
          selectedIcon: const Icon(Icons.auto_awesome),
          label: l.navIntro,
        ),
      );
      destinations.add(
        NavigationDestination(
          icon: const Icon(Icons.chat_bubble_outline),
          selectedIcon: const Icon(Icons.chat_bubble),
          label: l.navAssistant,
        ),
      );
    }

    if (!introLayout) {
      destinations.add(
        NavigationDestination(
          icon: const Icon(Icons.receipt_long_outlined),
          selectedIcon: const Icon(Icons.receipt_long),
          label: TransactionStrings.of(context).transactionsTab,
        ),
      );
      destinations.add(
        NavigationDestination(
          icon: const Icon(Icons.pie_chart_outline),
          selectedIcon: const Icon(Icons.pie_chart),
          label: l.moreBudgets,
        ),
      );
      destinations.add(
        NavigationDestination(
          icon: const Icon(Icons.more_horiz),
          selectedIcon: const Icon(Icons.more_horiz),
          label: l.navMore,
        ),
      );
    }

    return destinations;
  }

  // fork: every other tab brings its own header
  Widget _introTab(Widget screen) {
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).navIntro),
        actions: const [TabActions()],
      ),
      body: WithSyncBanner(child: screen),
    );
  }

  // fork: the assistant is no longer a tab, so More opens it as a page
  Future<void> _openAssistant() async {
    final authProvider = context.read<AuthProvider>();
    if (!authProvider.aiEnabled && !await askToEnableAi(context)) return;
    if (!mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ChatListScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Consumer<AuthProvider>(
      builder: (context, authProvider, _) {
        final introLayout = authProvider.isIntroLayout;
        const chatIndex = 1;
        final screens = _buildScreens(
          introLayout,
          () => _handleDestinationSelected(chatIndex, authProvider, introLayout),
        );
        final destinations = _buildDestinations(introLayout, l);

        if (_currentIndex >= destinations.length) {
          _currentIndex = 0;
        }
        final shownIndex = _isSettingsOpen ? screens.length - 1 : _currentIndex;

        return Scaffold(
          body: PopScope(
            canPop: !_isSettingsOpen,
            onPopInvokedWithResult: (didPop, _) {
              // A tab can hold back as well
              if (!didPop && _isSettingsOpen) _closeSettings();
            },
            child: TabActionsScope(
              onOpenSettings: _openSettings,
              child: IndexedStack(
                index: shownIndex,
                // fork: a hidden tab stays alive and must not open the keyboard
                children: [
                  for (final (index, screen) in screens.indexed)
                    ExcludeFocus(excluding: index != shownIndex, child: screen),
                ],
              ),
            ),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _currentIndex,
            onDestinationSelected: (index) {
              _handleDestinationSelected(index, authProvider, introLayout);
            },
            destinations: destinations,
          ),
        );
      },
    );
  }
}
