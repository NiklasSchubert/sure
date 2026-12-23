import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../fork/strings/upstream_texts.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../widgets/sure_logo.dart';
import '../fork/budget_widget_launch.dart';
import '../fork/budgets_tab.dart';
import '../fork/sync_banner.dart';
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
    setState(() => _currentIndex = _budgetsIndex);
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
      screens.add(IntroScreen(onStartChat: onStartChat));
      screens.add(const ChatListScreen());
    }

    screens.add(const SettingsScreen());

    return screens;
  }

  Future<void> _handleDestinationSelected(
    int index,
    AuthProvider authProvider,
    bool introLayout,
  ) async {
    const chatIndex = 1;

    if (introLayout && index == chatIndex && !authProvider.aiEnabled) {
      final enabled = await _showEnableAiPrompt();
      if (!enabled) {
        return;
      }
    }

    if (mounted) {
      setState(() {
        _currentIndex = index;
      });

      if (!introLayout && index == 0) {
        _dashboardKey.currentState?.reloadPreferences();
      }
    }
  }

  Future<void> _handleSelectSettings(AuthProvider authProvider, bool introLayout) async {
    final settingsIndex = introLayout ? 2 : 4;
    await _handleDestinationSelected(settingsIndex, authProvider, introLayout);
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

  PreferredSizeWidget _buildTopBar(AuthProvider authProvider, bool introLayout) {
    return AppBar(
      automaticallyImplyLeading: false,
      toolbarHeight: 60,
      elevation: 0,
      titleSpacing: 0,
      centerTitle: false,
      actionsPadding: EdgeInsets.zero,
      title: Container(
        width: 60,
        height: 60,
        alignment: Alignment.topLeft,
        child: const Padding(
          padding: EdgeInsets.only(top: 12, left: 12),
          child: SureLogo(),
        ),
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Center(
            child: Tooltip(
              message: translated(context, 'Toggle privacy'),
              child: InkWell(
                onTap: () => context.read<PrivacyProvider>().toggle(),
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: Icon(
                    context.watch<PrivacyProvider>().hidden
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    semanticLabel: translated(context, 'Toggle privacy'),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Center(
            child: InkWell(
              onTap: () {
                _handleSelectSettings(authProvider, introLayout);
              },
              child: const SizedBox(
                width: 36,
                height: 36,
                child: Icon(Icons.settings_outlined),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // fork: the assistant is no longer a tab, so More opens it as a page
  Future<void> _openAssistant() async {
    final authProvider = context.read<AuthProvider>();
    if (!authProvider.aiEnabled && !await _showEnableAiPrompt()) return;
    if (!mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ChatListScreen()),
    );
  }

  Future<bool> _showEnableAiPrompt() async {
    final l = AppLocalizations.of(context);
    final authProvider = Provider.of<AuthProvider>(context, listen: false);

    final shouldEnable = await showDialog<bool>(
      context: context,
      builder: (context) {
        final dl = AppLocalizations.of(context);
        return AlertDialog(
          title: Text(dl.navEnableAiChatTitle),
          content: Text(dl.navEnableAiChatContent),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(dl.navEnableAiChatNotNow),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(dl.navEnableAiChatConfirm),
            ),
          ],
        );
      },
    );

    if (shouldEnable != true) {
      return false;
    }

    final enabled = await authProvider.enableAi();

    if (!enabled && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(translated(context, authProvider.errorMessage ?? l.navEnableAiChatFailed)),
          backgroundColor: Colors.red,
        ),
      );
    }

    return enabled;
  }

  int _resolveBottomSelectedIndex(List<NavigationDestination> destinations) {
    if (destinations.isEmpty) {
      return 0;
    }

    if (_currentIndex < 0) {
      return 0;
    }

    if (_currentIndex >= destinations.length) {
      return destinations.length - 1;
    }

    return _currentIndex;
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
        final bottomNavIndex = _resolveBottomSelectedIndex(destinations);

        if (_currentIndex >= screens.length) {
          _currentIndex = 0;
        }

        return Scaffold(
          appBar: _buildTopBar(authProvider, introLayout),
          body: WithSyncBanner(
            child: IndexedStack(
              index: _currentIndex,
              // fork: a hidden tab stays alive and must not open the keyboard
              children: [
                for (final (index, screen) in screens.indexed)
                  ExcludeFocus(excluding: index != _currentIndex, child: screen),
              ],
            ),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: bottomNavIndex,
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
