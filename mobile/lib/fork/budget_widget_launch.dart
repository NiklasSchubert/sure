import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../services/log_service.dart';

/// Calls [openBudgets] when a budget widget opened the app, at launch or
/// while it runs. Cancel the subscription with the caller.
StreamSubscription<Uri?>? listenForBudgetWidgetLaunch(VoidCallback openBudgets) {
  final hasWidgets = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  if (!hasWidgets) return null;

  void openIfFromWidget(Uri? uri) {
    if (uri != null) openBudgets();
  }

  HomeWidget.initiallyLaunchedFromHomeWidget().then(openIfFromWidget).catchError((Object e) {
    LogService.instance.warning('BudgetWidgets', 'Launch check failed: ${e.runtimeType}');
  });
  return HomeWidget.widgetClicked.listen(openIfFromWidget);
}
