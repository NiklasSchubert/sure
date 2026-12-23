import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/budget_edit_service.dart';
import 'package:sure_mobile/fork/budget_rollover_service.dart';
import 'package:sure_mobile/fork/strings/budget_strings.dart';
import 'package:sure_mobile/providers/budgets_provider.dart';
import 'package:sure_mobile/screens/budgets_screen.dart';
import 'package:sure_mobile/services/budgets_service.dart';
import 'package:sure_mobile/services/preferences_service.dart';

import '../support/budget_fixtures.dart';
import '../support/feedback.dart';
import '../support/refused_connection.dart';
import 'support/budget_screen_harness.dart';

void main() {
  late Object refused;
  setUpAll(() async => refused = await refusedConnection());

  late List<http.Request> loads;
  late List<http.Request> switches;
  late List<http.Request> edits;
  late List<Map<String, dynamic>> categories;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PreferencesService.resetForTest();
    loads = [];
    switches = [];
    edits = [];
    categories = octoberCategories();
  });

  Future<void> openSheet(WidgetTester tester, String categoryId) async {
    // The amount line is the only underlined text of a row
    await tester.tap(
      find.descendant(
        of: find.byKey(ValueKey('budget-category-$categoryId')),
        matching: find.byWidgetPredicate(
          (w) => w is Text && w.style?.decoration == TextDecoration.underline,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openFrom(
    WidgetTester tester,
    String categoryId, {
    Future<http.Response> Function()? answer,
    String? token = 'token',
  }) async {
    String? currentToken = 'token';
    final client = MockClient((request) async {
      switches.add(request);
      return answer == null ? http.Response('{}', 200) : await answer();
    });
    await pumpBudgetScreen(
      tester,
      BudgetsScreen(
        provider: BudgetsProvider(
          service: BudgetsService(client: budgetsMockClient(log: loads, categories: categories)),
          clock: () => DateTime(2026, 10, 19),
        ),
        accessTokenLoader: () async => currentToken,
        budgetEditService: BudgetEditService(
          client: MockClient((request) async {
            edits.add(request);
            return http.Response('{}', 200);
          }),
        ),
        budgetRolloverService: BudgetRolloverService(client: client),
      ),
    );
    await openSheet(tester, categoryId);
    currentToken = token;
    loads.clear();
  }

  final rollover = find.byType(SwitchListTile);
  bool isOn(WidgetTester tester) => tester.widget<SwitchListTile>(rollover).value;

  testWidgets('shows whether the category rolls over and what that means', (tester) async {
    await openFrom(tester, 'bc_transport');

    expect(isOn(tester), isTrue);
    expect(find.text('Rollover'), findsOneWidget);
    expect(find.textContaining('Also applies to all later months.'), findsOneWidget);
    expect(find.textContaining('shares its parent'), findsNothing);
  });

  testWidgets('a category sharing its parent budget says that nothing is carried', (tester) async {
    await openFrom(tester, 'bc_restaurants');

    expect(isOn(tester), isFalse);
    expect(find.textContaining('shares its parent'), findsOneWidget);
  });

  testWidgets('switching saves at once, reloads and keeps a typed amount', (tester) async {
    await openFrom(tester, 'bc_transport');
    await tester.enterText(find.byType(TextField), '350');

    await tester.tap(rollover);
    await tester.pumpAndSettle();

    expect(switches.single.method, 'PATCH');
    expect(switches.single.url.path, '/api/v1/budget_categories/bc_transport/rollover');
    expect(jsonDecode(switches.single.body), {'enabled': false});
    expect(isOn(tester), isFalse);
    expect(find.widgetWithText(TextField, '350'), findsOneWidget);
    expect(loads.map((r) => r.url.path), contains('/api/v1/budgets/budget_oct'));

    await tester.tap(rollover);
    await tester.pumpAndSettle();

    expect(jsonDecode(switches.last.body), {'enabled': true});
    expect(isOn(tester), isTrue);
  });

  testWidgets('the row shows the carried amount until it is switched off', (tester) async {
    await openFrom(
      tester,
      'bc_transport',
      answer: () async {
        categories.last
          ..['rollover_enabled'] = false
          ..['rolled_over_amount'] = r'$0.00'
          ..['rolled_over_amount_cents'] = 0;
        return http.Response('{}', 200);
      },
    );
    expect(find.textContaining(r'$50.00'), findsOneWidget);

    await tester.tap(rollover);
    await tester.pumpAndSettle();
    expect(find.textContaining(r'$50.00'), findsNothing);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await openSheet(tester, 'bc_transport');
    expect(isOn(tester), isFalse);
  });

  testWidgets('a change makes other months load again', (tester) async {
    await openFrom(tester, 'bc_transport');
    Future<int> requestsFor(String tooltip) async {
      loads.clear();
      await tester.tap(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
      return loads.length;
    }

    Future<void> closeSheet() async {
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
    }

    await closeSheet();
    expect(await requestsFor('Next month'), isPositive);
    await requestsFor('Previous month');
    expect(await requestsFor('Next month'), 0);
    await requestsFor('Previous month');

    await openSheet(tester, 'bc_transport');
    await tester.tap(rollover);
    await tester.pumpAndSettle();
    await closeSheet();

    expect(await requestsFor('Next month'), isPositive);
  });

  testWidgets('switching twice before the answer sends one request', (tester) async {
    final answer = Completer<http.Response>();
    await openFrom(tester, 'bc_transport', answer: () => answer.future);

    final onChanged = tester.widget<SwitchListTile>(rollover).onChanged;
    onChanged?.call(false);
    onChanged?.call(true);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(rollover).onChanged, isNull);
    expect(spinnerIn<SwitchListTile>('Rollover'), findsOneWidget);
    answer.complete(http.Response('{}', 200));
    await tester.pumpAndSettle();

    expect(switches, hasLength(1));
    expect(spinnerIn<SwitchListTile>('Rollover'), findsNothing);
    expect(isOn(tester), isFalse);
  });

  testWidgets('an amount can be saved while the switch is still running', (tester) async {
    final answer = Completer<http.Response>();
    await openFrom(tester, 'bc_transport', answer: () => answer.future);
    await tester.enterText(find.byType(TextField), '350');
    await tester.tap(rollover);
    await tester.pump();

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(jsonDecode(edits.single.body), {
      'budget_category': {'budgeted_spending': '350.00'},
    });
    expect(rollover, findsNothing);
    expect(loads, isNotEmpty);

    loads.clear();
    answer.complete(http.Response('{}', 200));
    await tester.pumpAndSettle();

    expect(switches, hasLength(1));
    expect(loads.map((r) => r.url.path), contains('/api/v1/budgets/budget_oct'));
    expect(find.byType(BudgetsScreen), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  const unclear =
      'No clear answer from the server, the rollover may have changed. You can switch it again.';
  for (final (name, status, message) in [
    ('succeeds', 200, null),
    ('fails', 403, 'Could not change the rollover'),
    ('gets no clear answer', 500, unclear),
  ]) {
    testWidgets('dismissed while the change $name, only the sheet closes', (tester) async {
      final answer = Completer<http.Response>();
      await openFrom(tester, 'bc_transport', answer: () => answer.future);
      await tester.tap(rollover);
      await tester.pump();

      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(rollover, findsOneWidget);
      answer.complete(http.Response('{}', status));
      await tester.pumpAndSettle();

      expect(rollover, findsNothing);
      expect(find.byType(BudgetsScreen), findsOneWidget);
      expect(find.byType(SnackBar), message == null ? findsNothing : findsOneWidget);
      if (message != null) expect(find.text(message), findsOneWidget);
      expect(loads, status == 403 ? isEmpty : isNotEmpty);
    });
  }

  for (final (name, answer) in [
    ('no connection', () async => throw http.ClientException('offline')),
    ('a server error', () async => http.Response('{"error":"Internal oops"}', 500)),
    ('a success that cannot be read', () async => http.Response('<html>', 200)),
  ]) {
    testWidgets('$name reloads the budget and lets the user repeat the switch', (tester) async {
      await openFrom(tester, 'bc_transport', answer: answer);
      await tester.enterText(find.byType(TextField), '350');

      await tester.tap(rollover);
      await tester.pumpAndSettle();

      expect(find.text(unclear), findsOneWidget);
      expect(find.widgetWithText(TextField, '350'), findsOneWidget);
      expect(loads.map((r) => r.url.path), contains('/api/v1/budgets/budget_oct'));

      await tester.tap(rollover);
      await tester.pumpAndSettle();

      expect(switches.map((r) => jsonDecode(r.body)), [
        {'enabled': false},
        {'enabled': false},
      ]);
    });
  }

  testWidgets('switches back while the server is off', (tester) async {
    await openFrom(tester, 'bc_transport', answer: () async => throw refused);
    await tester.tap(rollover);
    await tester.pumpAndSettle();
    expect(find.text('Sure cannot be reached at the moment. Nothing was saved. Please try again.'), findsOneWidget);
    expect(loads, isEmpty);
  });

  for (final (name, status, body, message) in [
    ('a refusal', 422, '{"error":"uncategorized","message":"Not this one"}', 'Not this one'),
    (
      'a budget shared read-only',
      404,
      '{"error":"record_not_found"}',
      'This budget is shared with you read-only',
    ),
    (
      'a server without the endpoint',
      404,
      '{"status":404,"error":"Not Found"}',
      'The server cannot change the rollover from the app yet',
    ),
  ]) {
    testWidgets('$name says so and switches back', (tester) async {
      await openFrom(tester, 'bc_transport', answer: () async => http.Response(body, status));

      await tester.tap(rollover);
      await tester.pumpAndSettle();

      expect(find.text(message), findsOneWidget);
      expect(isOn(tester), isTrue);
      expect(tester.widget<SwitchListTile>(rollover).onChanged, isNotNull);
      expect(loads, isEmpty);
    });
  }

  testWidgets('an ended session sends nothing and switches back', (tester) async {
    await openFrom(tester, 'bc_transport', token: null);

    await tester.tap(rollover);
    await tester.pumpAndSettle();

    expect(find.text(const BudgetStrings(Locale('en')).signInAgain), findsOneWidget);
    expect(switches, isEmpty);
    expect(isOn(tester), isTrue);
    expect(loads, isEmpty);
  });
}
