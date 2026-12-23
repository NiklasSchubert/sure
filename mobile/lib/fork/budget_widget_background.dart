import 'package:flutter/widgets.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../services/api_config.dart';
import '../services/budgets_service.dart';
import '../services/log_service.dart';
import 'background_access_token.dart';
import 'budget_widget_refresh.dart';

const _refreshTask = 'budget-widget-refresh';
const _refreshInterval = Duration(minutes: 30);
const foregroundSinceKey = 'fork.app_foreground_since';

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
  await prefs.setInt(foregroundSinceKey, DateTime.now().millisecondsSinceEpoch);
}

Future<void> markAppInBackground() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(foregroundSinceKey);
}

Future<bool> _isAppInForeground() async {
  final prefs = await SharedPreferences.getInstance();
  // Written by the app's isolate after this one cached it
  await prefs.reload();
  final since = prefs.getInt(foregroundSinceKey);
  if (since == null) return false;

  final markAge = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(since));
  return markAge < _foregroundMarkLifetime;
}

/// The app can sign out or in at any moment, which this isolate only sees in the
/// stored session.
Future<void> refreshStoredSessionsWidgets({BudgetsService? service}) async {
  final accessToken = await backgroundAccessToken();
  if (accessToken != null) {
    await refreshBudgetWidgets(
      accessToken: accessToken,
      service: service,
      isStillWanted: () => isStoredAccessToken(accessToken),
    );
  }
  if (!await hasStoredSession()) await showBudgetWidgetsLoggedOut();
}

@pragma('vm:entry-point')
void budgetWidgetCallbackDispatcher() {
  Workmanager().executeTask((_, __) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      final hasWidgets = (await HomeWidget.getInstalledWidgets()).isNotEmpty;
      if (!hasWidgets || await _isAppInForeground()) return true;

      await ApiConfig.initialize();
      await refreshStoredSessionsWidgets();
    } catch (e) {
      LogService.instance.warning('BudgetWidgets', 'Background refresh failed: ${e.runtimeType}');
    }
    // A failed run waits for the next period instead of retrying sooner
    return true;
  });
}
