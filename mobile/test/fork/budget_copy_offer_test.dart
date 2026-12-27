import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/budget_copy_service.dart';
import 'package:sure_mobile/fork/budget_widget_refresh.dart';
import 'package:sure_mobile/providers/budgets_provider.dart';
import 'package:sure_mobile/screens/budgets_screen.dart';
import 'package:sure_mobile/services/budgets_service.dart';
import 'package:sure_mobile/services/preferences_service.dart';
import 'package:sure_mobile/widgets/sure_button.dart';

import '../support/budget_fixtures.dart';
import '../support/taps.dart';
import 'support/budget_screen_harness.dart';

void main() {
  const homeWidgets = MethodChannel('home_widget');
  const noBudgetText = 'No budget for October 2026';
  late List<Map<String, dynamic>> budgets;
  late List<http.Request> requests;
  late List<Object?> savedWidgetKeys;

  setUp(() {
    savedWidgetKeys = [];
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(homeWidgets, (call) async {
      if (call.method == 'saveWidgetData') savedWidgetKeys.add((call.arguments as Map)['id']);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(homeWidgets, null));
    SharedPreferences.setMockInitialValues({});
    PreferencesService.resetForTest();
    budgets = [];
    requests = [];
  });

  Map<String, dynamic> option({String? targetId, Map<String, String>? owner, String source = 'August 2026'}) => {
        'owner': owner,
        'target': {'id': targetId, 'name': 'October 2026'},
        'source': {'id': 'budget_aug', 'name': source},
      };

  http.Response listOf(List<Map<String, dynamic>> options, {bool personal = false}) => http.Response(
        jsonEncode({'personal_budgets': personal, 'budget_copies': options}),
        200,
      );

  Future<void> pump(
    WidgetTester tester, {
    required FutureOr<http.Response> Function() onList,
    FutureOr<http.Response> Function()? onCopy,
    bool settle = true,
  }) {
    final copyClient = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET') return onList();
      return onCopy == null ? http.Response('{}', 201) : onCopy();
    });
    return pumpBudgetScreen(
      tester,
      BudgetsScreen(
        provider: BudgetsProvider(
          service: BudgetsService(
            client: MockClient((request) => budgetsMockHandler(budgets: budgets)(request)),
          ),
          clock: () => DateTime(2026, 10, 19),
        ),
        accessTokenLoader: () async => 'token',
        budgetCopyService: BudgetCopyService(client: copyClient),
      ),
      settle: settle,
    );
  }

  Iterable<http.Request> copies() => requests.where((r) => r.method == 'POST');

  testWidgets('a month without a budget is filled from the named one', (tester) async {
    await pump(
      tester,
      onList: () => listOf([if (budgets.isEmpty) option()]),
      onCopy: () {
        budgets = [budgetJson()];
        return http.Response('{}', 201);
      },
    );
    expect(requests.single.url.query, 'month=2026-10');
    expect(
      find.text('You can copy the budget for October 2026 from August 2026.'),
      findsOneWidget,
    );
    expect(find.text(noBudgetText), findsNothing);
    expect(savedWidgetKeys, isEmpty);

    await tapControl(tester, find.text('Copy budget'));
    await tester.pumpAndSettle();

    expect(copies().single.url.path, '/api/v1/budget_copies');
    expect(jsonDecode(copies().single.body), {
      'budget_copy': {'month': '2026-10', 'owner': 'household'},
    });
    expect(find.text('Budget copied from August 2026'), findsOneWidget);
    expect(find.text('Copy budget'), findsNothing);
    expect(find.text(r'$2,000.00'), findsOneWidget);
    expect(savedWidgetKeys, contains(budgetWidgetSnapshotKey));
  });

  testWidgets('a budget that is not set up only offers its own past', (tester) async {
    budgets = [budgetJson(initialized: false)];
    await pump(
      tester,
      onList: () => listOf([
        option(targetId: 'budget_oct', owner: {'id': 'u1', 'name': 'Alex'}),
        option(targetId: 'budget_other', source: 'July 2026'),
      ]),
    );

    expect(find.textContaining('July 2026'), findsNothing);
    await tapControl(tester, find.text('Copy budget'));
    await tester.pumpAndSettle();

    expect(jsonDecode(copies().single.body), {
      'budget_copy': {'month': '2026-10', 'owner': 'u1'},
    });
  });

  testWidgets('without personal budgets no owner is named', (tester) async {
    await pump(tester, onList: () => listOf([option()]));

    expect(find.text('Copy budget'), findsOneWidget);
    expect(find.text('Household'), findsNothing);
  });

  testWidgets('household and personal budget are set up one after the other', (tester) async {
    const alex = {'id': 'u1', 'name': 'Alex'};
    final household = budgetJson(budgetedCents: 200000);
    final personal = budgetJson(id: 'budget_alex', budgetedCents: 70000);
    await pump(
      tester,
      onList: () => listOf(
        personal: true,
        [
          if (!budgets.contains(household)) option(),
          if (!budgets.contains(personal)) option(owner: alex),
        ],
      ),
      onCopy: () {
        final owner = (jsonDecode(requests.last.body) as Map)['budget_copy']['owner'];
        final created = owner == 'household' ? household : personal;
        budgets = [...budgets, created];
        return http.Response(jsonEncode(created), 201);
      },
    );
    expect(find.text('Household'), findsOneWidget);
    expect(find.text('Alex'), findsOneWidget);

    await tapControl(tester, find.text('Copy budget').first);
    await tester.pumpAndSettle();

    expect(find.text(r'$2,000.00'), findsOneWidget);
    expect(find.text('Household'), findsNothing);
    expect(find.text('Alex'), findsOneWidget);

    await tapControl(tester, find.text('Copy budget'));
    await tester.pumpAndSettle();

    expect(copies().map((r) => (jsonDecode(r.body) as Map)['budget_copy']['owner']), ['household', 'u1']);
    expect(find.text(r'$700.00'), findsOneWidget);
    expect(find.text('Copy budget'), findsNothing);
  });

  testWidgets('a budget with nothing to copy keeps its message beside another offer', (tester) async {
    budgets = [budgetJson(initialized: false)];
    await pump(tester, onList: () => listOf([option(owner: {'id': 'u1', 'name': 'Alex'})], personal: true));

    expect(find.textContaining('Tap the pencil at the top to set them'), findsOneWidget);
    expect(find.byTooltip('Edit budget'), findsOneWidget);
    expect(find.text('Alex'), findsOneWidget);
  });

  testWidgets('pressing Copy twice copies once', (tester) async {
    final answer = Completer<http.Response>();
    await pump(tester, onList: () => listOf([option()]), onCopy: () => answer.future);

    final copy = tester.widget<SureButton>(find.byType(SureButton)).onPressed;
    copy?.call();
    copy?.call();
    await tester.pump();
    expect(tester.widget<SureButton>(find.byType(SureButton)).loading, isTrue);
    answer.complete(http.Response('{}', 201));
    await tester.pumpAndSettle();

    expect(copies(), hasLength(1));
  });

  testWidgets('an answer that got lost still shows the budget', (tester) async {
    await pump(
      tester,
      onList: () => listOf([option()]),
      onCopy: () {
        budgets = [budgetJson()];
        throw http.ClientException('connection reset');
      },
    );

    await tapControl(tester, find.text('Copy budget'));
    await tester.pumpAndSettle();

    expect(find.textContaining('No clear answer from the server'), findsOneWidget);
    expect(find.text(r'$2,000.00'), findsOneWidget);
  });

  for (final (name, onList) in [
    ('nothing to copy', () => listOf([])),
    ('a server without the endpoint', () => http.Response('<html>', 404)),
    ('no connection', () => throw http.ClientException('offline')),
  ]) {
    testWidgets('$name leaves the usual message', (tester) async {
      await pump(tester, onList: onList);

      expect(find.text(noBudgetText), findsOneWidget);
      expect(find.text('Copy budget'), findsNothing);
    });
  }

  testWidgets('waits for the answer before it says there is no budget', (tester) async {
    final answer = Completer<http.Response>();
    await pump(tester, onList: () => answer.future, settle: false);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text(noBudgetText), findsNothing);

    answer.complete(listOf([]));
    await tester.pumpAndSettle();

    expect(find.text(noBudgetText), findsOneWidget);
  });

  testWidgets('a budget set up elsewhere meanwhile is loaded', (tester) async {
    await pump(
      tester,
      onList: () => listOf([option()]),
      onCopy: () {
        budgets = [budgetJson()];
        return http.Response('{"error":"already_initialized","message":"x"}', 422);
      },
    );

    await tapControl(tester, find.text('Copy budget'));
    await tester.pumpAndSettle();

    expect(find.text('This budget has already been set up'), findsOneWidget);
    expect(find.text(r'$2,000.00'), findsOneWidget);
  });

  for (final (name, onCopy, message) in [
    (
      'nothing to copy any more',
      () => http.Response('{"error":"no_source","message":"No previous budget found"}', 422),
      'No previous budget found',
    ),
    (
      'no write permission',
      () => http.Response('{"error":"record_not_found"}', 404),
      'This budget is shared with you read-only',
    ),
    ('a refusal without a text', () => http.Response('', 403), 'Could not copy the budget'),
  ]) {
    testWidgets('$name is shown and the offer stays', (tester) async {
      await pump(tester, onList: () => listOf([option()]), onCopy: onCopy);

      await tapControl(tester, find.text('Copy budget'));
      await tester.pumpAndSettle();

      expect(find.text(message), findsOneWidget);
      expect(find.text('Copy budget'), findsOneWidget);
    });
  }
}
