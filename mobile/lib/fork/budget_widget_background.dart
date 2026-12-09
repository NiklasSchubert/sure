import 'package:flutter/widgets.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../services/api_config.dart';
import '../services/log_service.dart';
import 'background_access_token.dart';
import 'budget_widget_refresh.dart';

const _refreshTask = 'budget-widget-refresh';
const _refreshInterval = Duration(minutes: 30);
const _foregroundSinceKey = 'fork.app_foreground_since';

// A crash can leave the mark behind; it must not stop refreshes for good
const _foregroundMarkLifetime = Duration(hours: 12);

/// Refreshes the widgets every half hour while there is a network, also
/// when the app is closed.
Future<void> scheduleBudgetWidgetRefresh() async {
  await Workmanager().initialize(budgetWidgetCallbackDispatcher);
  await Workmanager().registerPeriodicTask(
    _refreshTask,
    _refreshTask,
    frequency: _refreshInterval,
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
  );
}

/// Marks the app as open, so the background refresh leaves the session to it:
/// two refreshes of one token at the same moment would sign the user out.
Future<void> markAppInForeground() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setInt(_foregroundSinceKey, DateTime.now().millisecondsSinceEpoch);
}

Future<void> markAppInBackground() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(_foregroundSinceKey);
}

Future<bool> _isAppInForeground() async {
  final prefs = await SharedPreferences.getInstance();
  // Written by the app's isolate after this one cached it
  await prefs.reload();
  final since = prefs.getInt(_foregroundSinceKey);
  if (since == null) return false;

  final markAge = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(since));
  return markAge < _foregroundMarkLifetime;
}

@pragma('vm:entry-point')
void budgetWidgetCallbackDispatcher() {
  Workmanager().executeTask((_, __) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      final hasWidgets = (await HomeWidget.getInstalledWidgets()).isNotEmpty;
      if (!hasWidgets || await _isAppInForeground()) return true;

      await ApiConfig.initialize();
      final accessToken = await backgroundAccessToken();
      if (accessToken == null) {
        if (!await hasStoredSession()) await showBudgetWidgetsLoggedOut();
        return true;
      }

      await refreshBudgetWidgets(accessToken: accessToken);
    } catch (e) {
      LogService.instance.warning('BudgetWidgets', 'Background refresh failed: ${e.runtimeType}');
    }
    // A failed run waits for the next period instead of retrying sooner
    return true;
  });
}
