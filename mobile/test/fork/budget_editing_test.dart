import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/budget_edit_service.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/budgets_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/screens/budgets_screen.dart';
import 'package:sure_mobile/services/budgets_service.dart';
import 'package:sure_mobile/services/preferences_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/budget_fixtures.dart';
import '../support/unsaved_edits.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PreferencesService.resetForTest();
  });

  Future<List<http.Request>> pumpBudgets(
    WidgetTester tester, {
    int editStatus = 200,
    String currency = 'USD',
    List<http.Request>? loads,
  }) async {
    final edits = <http.Request>[];
    final provider = BudgetsProvider(
      service: BudgetsService(
        client: budgetsMockClient(
          log: loads,
          budgets: [budgetJson()..['currency'] = currency],
          categories: [for (final json in octoberCategories()) json..['currency'] = currency],
        ),
      ),
      clock: () => DateTime(2026, 10, 19),
    );
    final editClient = MockClient((request) async {
      edits.add(request);
      return http.Response(jsonEncode({'error': 'not_found'}), editStatus);
    });

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<PrivacyProvider>(
        create: (_) => PrivacyProvider(initialHidden: false),
        child: MaterialApp(
          theme: SureTheme.light,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: BudgetsScreen(
            provider: provider,
            accessTokenLoader: () async => 'token',
            budgetEditService: BudgetEditService(client: editClient),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return edits;
  }

  Finder amountLineOf(String categoryId) => find.descendant(
        of: find.byKey(ValueKey('budget-category-$categoryId')),
        matching: find.textContaining(' of '),
      );

  testWidgets('tapping a category amount saves the new amount', (tester) async {
    final edits = await pumpBudgets(tester);

    await tester.tap(amountLineOf('bc_transport'));
    await tester.pumpAndSettle();
    expect(find.text('Budget for Transport'), findsOneWidget);
    expect(find.widgetWithText(TextField, '300.00'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '350.5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(edits.map((r) => r.url.path), ['/api/v1/budget_categories/bc_transport']);
    expect(jsonDecode(edits.single.body), {
      'budget_category': {'budgeted_spending': '350.50'},
    });
  });

  testWidgets('a saved change makes other months load again', (tester) async {
    final loads = <http.Request>[];
    await pumpBudgets(tester, loads: loads);
    Future<int> requestsFor(String tooltip) async {
      loads.clear();
      await tester.tap(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
      return loads.length;
    }

    expect(await requestsFor('Next month'), isPositive);
    await requestsFor('Previous month');
    expect(await requestsFor('Next month'), 0);
    await requestsFor('Previous month');

    await tester.tap(amountLineOf('bc_transport'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(await requestsFor('Next month'), isPositive);
  });

  testWidgets('the edit action saves both totals', (tester) async {
    final edits = await pumpBudgets(tester);

    await tester.tap(find.byTooltip('Edit budget'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Budgeted spending'), '2100');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(edits.map((r) => r.url.path), ['/api/v1/budgets/budget_oct']);
    expect(jsonDecode(edits.single.body), {
      'budget': {'budgeted_spending': '2100.00', 'expected_income': '5000.00'},
    });
  });

  testWidgets('an amount typed with a decimal comma keeps its cents', (tester) async {
    final edits = await pumpBudgets(tester);

    await tester.tap(amountLineOf('bc_transport'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1.234,5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(jsonDecode(edits.single.body), {
      'budget_category': {'budgeted_spending': '1234.50'},
    });
  });

  for (final (currency, prefilled, typed, sent) in [
    ('JPY', '30000', '35000', '35000'),
    ('HUF', '30000', '35000', '35000'),
    ('KWD', '30.000', '35.125', '35.125'),
  ]) {
    testWidgets('$currency amounts keep their size', (tester) async {
      final edits = await pumpBudgets(tester, currency: currency);

      for (final (input, expected) in [(null, prefilled), (typed, sent)]) {
        await tester.tap(amountLineOf('bc_transport'));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(TextField, prefilled), findsOneWidget);
        if (input != null) await tester.enterText(find.byType(TextField), input);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(jsonDecode(edits.last.body), {
          'budget_category': {'budgeted_spending': expected},
        });
      }
    });
  }

  testWidgets('the totals follow the currency too', (tester) async {
    final edits = await pumpBudgets(tester, currency: 'JPY');

    await tester.tap(find.byTooltip('Edit budget'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(jsonDecode(edits.single.body), {
      'budget': {'budgeted_spending': '200000', 'expected_income': '500000'},
    });
  });

  testWidgets('decimals the currency does not have are not sent', (tester) async {
    final edits = await pumpBudgets(tester, currency: 'JPY');

    await tester.tap(amountLineOf('bc_transport'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0.5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(edits, isEmpty);
    expect(find.text('Enter an amount without decimal places'), findsOneWidget);
  });

  testWidgets('a negative amount is not sent', (tester) async {
    final edits = await pumpBudgets(tester);

    await tester.tap(amountLineOf('bc_transport'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '-5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(edits, isEmpty);
    expect(find.text('Enter an amount of 0 or more'), findsOneWidget);
  });

  testWidgets('a budget shared read-only says so', (tester) async {
    await pumpBudgets(tester, editStatus: 404);

    await tester.tap(amountLineOf('bc_transport'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('This budget is shared with you read-only'), findsOneWidget);
  });

  testWidgets('leaving asks only when an amount was edited', (tester) async {
    final edits = await pumpBudgets(tester);
    final sheet = find.text('Budget for Transport');
    Future<void> openSheet() async {
      await tester.tap(amountLineOf('bc_transport'));
      await tester.pumpAndSettle();
    }

    await openSheet();
    await expectNoQuestionBeforeLeaving(tester, sheet, leave: tapBesideSheet);

    await openSheet();
    await tester.enterText(find.byType(TextField), '350.5');
    await tester.pump();
    await expectQuestionBeforeLeaving(tester, sheet, leave: tapBesideSheet);

    await openSheet();
    await tester.enterText(find.byType(TextField), '350.5');
    await tester.pump();
    await tester.tap(find.text('Move money'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    expect(edits, isEmpty);
  });
}
