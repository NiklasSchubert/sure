import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';

import '../models/budget.dart';
import '../providers/budgets_provider.dart';
import '../services/budgets_service.dart';
import '../services/log_service.dart';
import 'budget_widget_snapshot.dart';
import 'session.dart';

/// Where the widgets read their snapshot; the Android side reads the same key.
const budgetWidgetSnapshotKey = 'budget_widget_snapshot';
const _loggedOutKey = 'budget_widget_logged_out';

const _widgetReceivers = [
  'am.sure.mobile.widget.BudgetArcWidgetReceiver',
  'am.sure.mobile.widget.BudgetBarWidgetReceiver',
];

final bool _hasHomeWidgets = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

int _latestRefresh = 0;

/// Loads the current budget period and hands it to the home screen widgets,
/// unless a later call has begun by then or [isStillWanted] says no. Only reads from Sure; it never starts
/// a bank sync.
Future<void> refreshBudgetWidgets({
  required String accessToken,
  BudgetsService? service,
  Future<bool> Function()? isStillWanted,
}) async {
  final session = Session.current;
  final refresh = ++_latestRefresh;
  final budgets = BudgetsProvider(service: service);
  try {
    await budgets.loadMonth(accessToken: accessToken);
    final isWanted = isStillWanted == null || await isStillWanted();
    if (isWanted && refresh == _latestRefresh && !session.isOver) {
      await publishBudgetWidgets(budgets);
    }
  } finally {
    budgets.dispose();
  }
}

/// Hands [budgets] to the home screen widgets when it holds the current
/// period, as the Budgets screen opens on.
Future<void> publishBudgetWidgets(BudgetsProvider budgets) async {
  final budget = budgets.budget;
  final isCurrentPeriod = budget != null && budget.current && budget.hasDerivedAmounts;
  final isSignedOut = Session.current.isOver;
  if (!_hasHomeWidgets || isSignedOut || budgets.error != null || !isCurrentPeriod) return;

  final snapshot = budgetWidgetSnapshot(budget: budget, categories: budgets.categories);
  await _writeWidgets(() async {
    await HomeWidget.saveWidgetData<String>(budgetWidgetSnapshotKey, jsonEncode(snapshot));
    await HomeWidget.saveWidgetData<bool>(_loggedOutKey, null);
  });
}

/// Brings the widgets up to date after a change to the period that starts in
/// [changedMonth], as what it has left can carry over into the current one.
/// [publishBudgetWidgets] has done so already when the current one is [shown].
Future<void> refreshBudgetWidgetsAfterChange({
  required Budget? shown,
  required DateTime changedMonth,
  required Future<String?> Function() accessToken,
  BudgetsService? service,
}) async {
  final isPublished = shown?.current ?? false;
  final isLaterMonth = changedMonth.isAfter(DateTime.now());
  if (!_hasHomeWidgets || isPublished || isLaterMonth) return;

  final session = Session.current;
  final token = await accessToken();
  if (token != null && !session.isOver) await refreshBudgetWidgets(accessToken: token, service: service);
}

/// Shows "Logged out" on the home screen widgets, without the numbers they
/// showed for the session that ended.
Future<void> showBudgetWidgetsLoggedOut() async {
  if (!_hasHomeWidgets) return;
  await _writeWidgets(() async {
    await HomeWidget.saveWidgetData<String>(budgetWidgetSnapshotKey, null);
    await HomeWidget.saveWidgetData<bool>(_loggedOutKey, true);
  });
}

/// Empties the home screen widgets without calling the user logged out.
Future<void> clearBudgetWidgets() async {
  if (!_hasHomeWidgets) return;
  await _writeWidgets(() async {
    await HomeWidget.saveWidgetData<String>(budgetWidgetSnapshotKey, null);
  });
}

/// Runs [save], then redraws every widget. Never throws: the widgets must
/// not break what updates them.
Future<void> _writeWidgets(Future<void> Function() save) async {
  try {
    await save();
    for (final receiver in _widgetReceivers) {
      await HomeWidget.updateWidget(qualifiedAndroidName: receiver);
    }
  } on MissingPluginException {
    // The engine running this has no widget plugin, as under flutter test
  } on PlatformException catch (e) {
    LogService.instance.warning('BudgetWidgets', 'Could not update the widgets: ${e.code}');
  }
}
