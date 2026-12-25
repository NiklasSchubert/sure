import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/budget_move_service.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/category_tile.dart';
import 'package:sure_mobile/providers/budgets_provider.dart';
import 'package:sure_mobile/screens/budgets_screen.dart';
import 'package:sure_mobile/services/budgets_service.dart';
import 'package:sure_mobile/services/preferences_service.dart';

import '../support/budget_fixtures.dart';
import '../support/feedback.dart';
import 'support/budget_screen_harness.dart';
import '../support/refused_connection.dart';
import '../support/unsaved_edits.dart';

void main() {
  late Object refused;
  setUpAll(() async => refused = await refusedConnection());

  late List<http.Request> loads;
  late List<http.Request> moves;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PreferencesService.resetForTest();
    loads = [];
    moves = [];
  });

  Future<void> openFrom(
    WidgetTester tester,
    String categoryId, {
    Future<http.Response> Function()? answer,
    bool hidden = false,
  }) async {
    final moveClient = MockClient((request) async {
      moves.add(request);
      return answer == null ? http.Response('{}', 200) : await answer();
    });
    await pumpBudgetScreen(
      tester,
      BudgetsScreen(
        provider: BudgetsProvider(
          service: BudgetsService(client: budgetsMockClient(log: loads)),
          clock: () => DateTime(2026, 10, 19),
        ),
        accessTokenLoader: () async => 'token',
        budgetMoveService: BudgetMoveService(client: moveClient),
      ),
      hidden: hidden,
    );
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
    await tester.tap(find.text('Move money'));
    await tester.pumpAndSettle();
    loads.clear();
  }

  Finder fieldOf(String side) => find.byKey(ValueKey('budget-move-$side'));

  Future<void> openPicker(WidgetTester tester, String side) async {
    await tester.tap(fieldOf(side));
    await tester.pumpAndSettle();
  }

  Finder tileOf(String category) => find.widgetWithText(CategoryTile, category);

  List<String?> offered(WidgetTester tester) => tester
      .widgetList<CategoryTile>(find.byType(CategoryTile))
      .map((tile) => tile.category?.name)
      .toList();

  /// [below] is the parent whose subcategories have to be opened first.
  Future<void> choose(
    WidgetTester tester,
    String side,
    String category, {
    String? below,
  }) async {
    await openPicker(tester, side);
    if (below != null) {
      await tester.tap(tileOf(below));
      await tester.pumpAndSettle();
    }
    await tester.tap(tileOf(category).last);
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, String amount) async {
    await tester.enterText(find.byType(TextField), amount);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Move'));
    await tester.pumpAndSettle();
  }

  testWidgets('moves money from the opened category and reloads the budget', (tester) async {
    await openFrom(tester, 'bc_transport');
    expect(find.text(r'$300.00 available'), findsOneWidget);

    await choose(tester, 'target', 'Gifts');
    await tester.enterText(find.byType(TextField), '50,25');
    await tester.pump();
    expect(find.text(r'$300.00 → $249.75'), findsOneWidget);
    expect(find.text(r'$0.00 → $50.25'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Move'));
    await tester.pumpAndSettle();

    expect(moves.single.method, 'POST');
    expect(moves.single.url.path, '/api/v1/budgets/budget_oct/moves');
    expect(jsonDecode(moves.single.body), {
      'budget_move': {'from_id': 'bc_transport', 'to_id': 'bc_gifts', 'amount': '50.25'},
    });
    expect(find.text('Money moved'), findsOneWidget);
    expect(find.byKey(const ValueKey('budget-move-source')), findsNothing);
    expect(loads.map((r) => r.url.path), contains('/api/v1/budgets/budget_oct'));
  });

  testWidgets('an overspent category is the one to receive', (tester) async {
    await openFrom(tester, 'bc_groceries');
    expect(find.textContaining(' available'), findsNothing);

    await choose(tester, 'source', 'Transport');
    await submit(tester, '120');

    expect(jsonDecode(moves.single.body), {
      'budget_move': {'from_id': 'bc_transport', 'to_id': 'bc_groceries', 'amount': '120.00'},
    });
  });

  testWidgets('a target that no longer fits the source is cleared', (tester) async {
    await openFrom(tester, 'bc_groceries');

    await choose(tester, 'source', 'Food', below: 'Food');
    await submit(tester, '10');

    expect(moves, isEmpty);
    expect(find.text('Choose a category'), findsOneWidget);
  });

  testWidgets('offers only categories that have something to give', (tester) async {
    await openFrom(tester, 'bc_groceries');

    await openPicker(tester, 'source');
    expect(find.text('Move from'), findsOneWidget);
    expect(offered(tester), ['Food', 'Transport']);
    expect(find.byType(NewCategoryTile), findsNothing);
    await tester.tap(tileOf('Food'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(BottomSheet).last, matching: tileOf('Groceries')), findsOneWidget);
    expect(tileOf('Restaurants'), findsNothing);
  });

  testWidgets('offers a target for the chosen source, not the source itself', (tester) async {
    await openFrom(tester, 'bc_transport');

    await openPicker(tester, 'target');
    expect(find.text('Move to'), findsOneWidget);
    expect(offered(tester), ['Food', 'Gifts']);
  });

  testWidgets('money can move between two subcategories', (tester) async {
    await openFrom(tester, 'bc_restaurants');
    await choose(tester, 'source', 'Groceries', below: 'Food');

    expect(
      find.descendant(of: fieldOf('source'), matching: find.text('Food > Groceries')),
      findsOneWidget,
    );
    await submit(tester, '10');
    expect(jsonDecode(moves.single.body), {
      'budget_move': {'from_id': 'bc_groceries', 'to_id': 'bc_restaurants', 'amount': '10.00'},
    });
  });

  testWidgets('a field shows the tile of its category, and closing the picker keeps it',
      (tester) async {
    await openFrom(tester, 'bc_transport');
    Finder avatarIn(String side) =>
        find.descendant(of: fieldOf(side), matching: find.byType(CategoryAvatar));
    CategoryAvatar tileIn(String side) => tester.widget(avatarIn(side));
    expect(tileIn('source').category?.color, '#4da568');
    expect(avatarIn('target'), findsNothing);
    expect(
      find.descendant(of: fieldOf('target'), matching: find.text('Choose category')),
      findsOneWidget,
    );

    await choose(tester, 'target', 'Gifts');
    expect(tileIn('target').category?.name, 'Gifts');
    await openPicker(tester, 'target');
    await tapBesideSheet(tester);
    await tester.pumpAndSettle();
    expect(tileIn('target').category?.name, 'Gifts');
  });

  testWidgets('sends nothing without a target or a possible amount', (tester) async {
    await openFrom(tester, 'bc_transport');

    await submit(tester, '0');
    expect(find.text('Choose a category'), findsOneWidget);
    expect(find.text('Enter an amount greater than zero'), findsOneWidget);

    await choose(tester, 'target', 'Gifts');
    await submit(tester, '300.01');
    expect(find.text('That is more than this category can give'), findsOneWidget);
    expect(find.text(r'$300.00 → $300.00'), findsOneWidget);
    expect(moves, isEmpty);
  });

  testWidgets('masks every amount while amounts are hidden', (tester) async {
    await openFrom(tester, 'bc_transport', hidden: true);
    await choose(tester, 'target', 'Gifts');
    await tester.enterText(find.byType(TextField), '50');
    await tester.pump();

    expect(find.text(r'$•••• available'), findsOneWidget);
    expect(find.text(r'$•••• → $••••'), findsNWidgets(2));
    expect(find.textContaining(RegExp(r'\$\d')), findsNothing);
  });

  testWidgets('says when an amount has decimals the currency lacks', (tester) async {
    await openFrom(tester, 'bc_transport');
    await choose(tester, 'target', 'Gifts');

    await submit(tester, '0.005');

    expect(find.text('Enter at most 2 decimal places'), findsOneWidget);
    expect(moves, isEmpty);
  });

  testWidgets('pressing Move twice moves once', (tester) async {
    final answer = Completer<http.Response>();
    await openFrom(tester, 'bc_transport', answer: () => answer.future);
    await choose(tester, 'target', 'Gifts');
    await tester.enterText(find.byType(TextField), '50');
    await tester.pump();

    final move = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Move')).onPressed;
    move?.call();
    move?.call();
    await tester.pump();
    expect(spinnerIn<FilledButton>('Move'), findsOneWidget);
    answer.complete(http.Response('{}', 200));
    await tester.pumpAndSettle();

    expect(moves, hasLength(1));
  });

  for (final (name, status, message) in [
    ('succeeds', 200, 'Money moved'),
    ('fails', 403, 'Could not move the money'),
  ]) {
    testWidgets('dismissed while the move $name, only the sheet closes', (tester) async {
      final answer = Completer<http.Response>();
      await openFrom(tester, 'bc_transport', answer: () => answer.future);
      await choose(tester, 'target', 'Gifts');
      await tester.enterText(find.byType(TextField), '50');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Move'));
      await tester.pump();

      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('budget-move-source')), findsOneWidget);
      answer.complete(http.Response('{}', status));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('budget-move-source')), findsNothing);
      expect(find.byType(BudgetsScreen), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      expect(loads, status == 200 ? isNotEmpty : isEmpty);
    });
  }

  const unclear =
      'No clear answer from the server, the change may have gone through. Check the budget before you try again.';
  for (final (name, answer, message) in [
    ('no connection', () async => throw http.ClientException('offline'), unclear),
    ('a server error', () async => http.Response('{"error":"Internal oops"}', 500), unclear),
    ('a success that cannot be read', () async => http.Response('<html>', 200), unclear),
    (
      'less left than the sheet knew',
      () async => http.Response('{"error":"insufficient_funds","message":"x"}', 422),
      'This category has less to give by now. Check the budget and try again.',
    ),
  ]) {
    testWidgets('$name closes the sheet and reloads the budget', (tester) async {
      await openFrom(tester, 'bc_transport', answer: answer);
      await choose(tester, 'target', 'Gifts');
      await submit(tester, '50');

      expect(find.text(message), findsOneWidget);
      expect(find.byKey(const ValueKey('budget-move-source')), findsNothing);
      expect(loads.map((r) => r.url.path), contains('/api/v1/budgets/budget_oct'));
    });
  }

  testWidgets('the sheet keeps the entries while the server is off', (tester) async {
    await openFrom(tester, 'bc_transport', answer: () async => throw refused);
    await choose(tester, 'target', 'Gifts');
    await submit(tester, '50');

    expect(find.text('Sure cannot be reached at the moment. Nothing was saved. Please try again.'), findsOneWidget);
    expect(find.widgetWithText(TextField, '50'), findsOneWidget);
    expect(loads, isEmpty);
  });

  final serverMessage = jsonEncode({'error': 'parent_child', 'message': 'Not between those two'});
  for (final (name, answer, message) in [
    (
      'a refusal shows why',
      () async => http.Response(serverMessage, 422),
      'Not between those two',
    ),
    (
      'a budget shared read-only says so',
      () async => http.Response('{"error":"record_not_found"}', 404),
      'This budget is shared with you read-only',
    ),
    (
      'a server without the endpoint says so',
      () async => http.Response('{"status":404,"error":"Not Found"}', 404),
      'The server cannot move money between categories yet',
    ),
  ]) {
    testWidgets('$name and keeps the sheet open', (tester) async {
      await openFrom(tester, 'bc_transport', answer: answer);
      await choose(tester, 'target', 'Gifts');
      await submit(tester, '50');

      expect(find.text(message), findsOneWidget);
      expect(find.widgetWithText(TextField, '50'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
      expect(loads, isEmpty);
    });
  }

  testWidgets('leaving asks only when an amount was entered', (tester) async {
    final sheet = find.byKey(const ValueKey('budget-move-source'));
    await openFrom(tester, 'bc_transport');
    await expectNoQuestionBeforeLeaving(tester, sheet, leave: tapBesideSheet);

    await openFrom(tester, 'bc_transport');
    await tester.enterText(find.byType(TextField), '50');
    await tester.pump();
    await expectQuestionBeforeLeaving(tester, sheet, leave: tapBesideSheet);
    expect(moves, isEmpty);
  });
}
