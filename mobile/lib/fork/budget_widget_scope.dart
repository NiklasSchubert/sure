import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/log_service.dart';
import 'budget_widget_background.dart';

/// Schedules the Android home screen widgets' background refresh, and tells
/// it when the app is open, as the Budgets screen keeps them current then.
class BudgetWidgetScope extends StatefulWidget {
  final Widget child;

  const BudgetWidgetScope({super.key, required this.child});

  @override
  State<BudgetWidgetScope> createState() => _BudgetWidgetScopeState();
}

class _BudgetWidgetScopeState extends State<BudgetWidgetScope> with WidgetsBindingObserver {
  static final bool _hasWidgets = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    if (!_hasWidgets) return;
    WidgetsBinding.instance.addObserver(this);
    markAppInForeground();
    scheduleBudgetWidgetRefresh().catchError((Object e) {
      LogService.instance.warning('BudgetWidgets', 'Could not schedule refreshes: ${e.runtimeType}');
    });
  }

  @override
  void dispose() {
    if (_hasWidgets) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        markAppInForeground();
      case AppLifecycleState.paused || AppLifecycleState.detached:
        markAppInBackground();
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
