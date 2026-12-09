import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/budget_widget_refresh.dart';
import 'package:sure_mobile/providers/budgets_provider.dart';
import 'package:sure_mobile/services/budgets_service.dart';

import '../support/budget_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('home_widget');
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        calls.add(call);
        return true;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> loadAndPublish(BudgetsService service) async {
    final budgets = BudgetsProvider(service: service);
    await budgets.loadMonth(accessToken: 'token');
    await publishBudgetWidgets(budgets);
    budgets.dispose();
  }

  const receivers = [
    'am.sure.mobile.widget.BudgetArcWidgetReceiver',
    'am.sure.mobile.widget.BudgetBarWidgetReceiver',
  ];

  // Saving null reads the old value first; only the writes matter here
  Iterable<MethodCall> writes() => calls.where((c) => c.method != 'getWidgetData');

  Map<String, Object?> savedData() => {
        for (final call in writes().where((c) => c.method == 'saveWidgetData'))
          (call.arguments as Map)['id'] as String: (call.arguments as Map)['data'],
      };

  Iterable<Object?> redrawn() =>
      writes().where((c) => c.method == 'updateWidget').map((c) => (c.arguments as Map)['qualifiedAndroidName']);

  test('hands the current period to both widgets, signed in', () async {
    await loadAndPublish(BudgetsService(client: budgetsMockClient()));

    final saved = savedData();
    expect(saved.keys, [budgetWidgetSnapshotKey, 'budget_widget_logged_out']);
    final snapshot = jsonDecode(saved[budgetWidgetSnapshotKey] as String) as Map<String, dynamic>;
    expect(snapshot['startDate'], '2026-10-01');
    expect(saved['budget_widget_logged_out'], isNull);
    expect(redrawn(), receivers);
  });

  test('a logout drops the numbers and shows both widgets logged out', () async {
    await showBudgetWidgetsLoggedOut();

    expect(savedData(), {budgetWidgetSnapshotKey: null, 'budget_widget_logged_out': true});
    expect(redrawn(), receivers);
  });

  test('leaves the widgets alone when the budget cannot be loaded', () async {
    await loadAndPublish(BudgetsService(client: budgetsMockClient(statusCode: 500)));

    expect(calls, isEmpty);
  });
}
