import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/budget_widget_refresh.dart';
import 'package:sure_mobile/models/budget.dart';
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

  test('a refresh overtaken by a later one does not publish', () async {
    final release = Completer<void>();
    final earlier = refreshBudgetWidgets(
      accessToken: 'token',
      service: BudgetsService(
        client: MockClient((request) async {
          await release.future;
          return budgetsMockHandler(budgets: [budgetJson(actualCents: 1)])(request);
        }),
      ),
    );
    await refreshBudgetWidgets(
      accessToken: 'token',
      service: BudgetsService(client: budgetsMockClient(budgets: [budgetJson(actualCents: 2)])),
    );
    release.complete();
    await earlier;

    final snapshot = jsonDecode(savedData()[budgetWidgetSnapshotKey] as String) as Map<String, dynamic>;
    expect((snapshot['lines'] as List).first, containsPair('spentCents', 2));
    expect(redrawn(), receivers);
  });

  group('after a change', () {
    final earlierMonth = DateTime(2020);

    Future<void> refreshAfterChange({required DateTime changedMonth, bool? showsCurrent}) =>
        refreshBudgetWidgetsAfterChange(
          shown: showsCurrent == null ? null : Budget.fromJson(budgetJson(current: showsCurrent)),
          changedMonth: changedMonth,
          accessToken: () async => 'token',
          service: BudgetsService(client: budgetsMockClient()),
        );

    for (final (name, showsCurrent) in [('another month', false), ('a month without a budget', null)]) {
      test('while the screen shows $name, the widgets get the current period', () async {
        await refreshAfterChange(changedMonth: earlierMonth, showsCurrent: showsCurrent);

        final snapshot = jsonDecode(savedData()[budgetWidgetSnapshotKey] as String) as Map<String, dynamic>;
        expect(snapshot['startDate'], '2026-10-01');
        expect(redrawn(), receivers);
      });
    }

    test('nothing more is loaded when the screen shows the current period', () async {
      await refreshAfterChange(changedMonth: earlierMonth, showsCurrent: true);

      expect(calls, isEmpty);
    });

    test('nothing more is loaded for a later month', () async {
      await refreshAfterChange(changedMonth: DateTime(2999), showsCurrent: false);

      expect(calls, isEmpty);
    });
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
