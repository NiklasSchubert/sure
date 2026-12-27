import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/household_settings_screen.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/strings/account_settings_strings.dart';

import '../support/messages.dart';
import 'support/account_settings_server.dart';

void main() {
  const strings = AccountSettingsStrings(Locale('en'));
  late AccountSettingsServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
    server = AccountSettingsServer();
  });

  Future<void> pump(WidgetTester tester) =>
      server.pump(tester, HouseholdSettingsScreen(store: server.store));

  Object householdChange(Map<String, Object?> changes) =>
      ['PATCH', 'family_settings', {'family': changes}];

  testWidgets('saves each choice', (tester) async {
    await pump(tester);

    await choose(tester, strings.country, 'United States');
    await choose(tester, strings.timezone, '(GMT+00:00) UTC');
    await choose(tester, strings.dateFormat, 'YYYY-MM-DD');
    await choose(tester, strings.serverLanguage, 'German (de)');
    await choose(tester, strings.newAccounts, strings.privateByDefault);
    await flip(tester, strings.autoNames);

    expect(server.writes, [
      householdChange({'country': 'US'}),
      householdChange({'timezone': 'Etc/UTC'}),
      householdChange({'date_format': '%Y-%m-%d'}),
      householdChange({'locale': 'de'}),
      householdChange({'default_account_sharing': 'private'}),
      householdChange({'auto_generate_transaction_names': true}),
    ]);
    expect(find.text('United States'), findsOneWidget);
    expect(find.text(strings.privateByDefault), findsOneWidget);
  });

  testWidgets('what budgets depend on loads them again', (tester) async {
    final before = categoryRevision.value;
    await pump(tester);

    await choose(tester, strings.country, 'United States');
    expect(categoryRevision.value, before);

    await tester.tap(find.widgetWithText(ListTile, strings.monthStart));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '15');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Day 15'));
    await tester.pumpAndSettle();
    expect(server.writes.last, householdChange({'month_start_day': 15}));
    expect(categoryRevision.value, before + 1);

    await flip(tester, strings.investmentAsSpending);
    expect(server.writes.last, householdChange({'investment_contributions_as_spending': false}));
    expect(categoryRevision.value, before + 2);
  });

  testWidgets('a member sees only what a member may change', (tester) async {
    server.becomeMember();
    await pump(tester);

    for (final title in [strings.householdName, strings.country, strings.monthStart]) {
      expect(find.text(title), findsOneWidget);
    }
    ListTile rowOf(String title) => tester.widget(find.widgetWithText(ListTile, title));
    expect(find.text('Our home'), findsOneWidget);
    expect(rowOf(strings.householdName).onTap, isNull);
    expect(rowOf(strings.country).onTap, isNotNull);
    expect(find.text(strings.additionalCurrencies), findsNothing);
    expect(find.text(strings.accountsAndTransactions), findsNothing);
    expect(find.byType(SwitchListTile), findsNothing);
  });

  testWidgets('the base currency is only shown', (tester) async {
    await pump(tester);

    final row = find.widgetWithText(ListTile, strings.baseCurrency);
    expect(tester.widget<ListTile>(row).onTap, isNull);
    expect(find.textContaining('EUR · Euro'), findsOneWidget);
  });

  testWidgets('renames the household', (tester) async {
    await pump(tester);

    await tester.tap(find.text(strings.householdName));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), ' Villa ');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(server.writes, [householdChange({'name': 'Villa'})]);
    expect(find.text('Villa'), findsOneWidget);
  });

  testWidgets('a group has a group name', (tester) async {
    server.household = {...server.household, 'moniker': 'Group'};
    await pump(tester);

    expect(find.text(strings.groupName), findsOneWidget);
    expect(find.text(strings.householdName), findsNothing);
  });

  testWidgets('a saved change counts although the budget shares fail to load', (tester) async {
    server.switchPreviewOn();
    await pump(tester);
    final budgets = categoryRevision.value;
    server.intercept =
        (request) => request.url.path.endsWith('/budget_shares') ? jsonResponse(null, 502) : null;

    await flip(tester, strings.personalBudgets);
    expect(find.byType(SnackBar), findsNothing);
    expect(switchOf(tester, strings.personalBudgets).value, isTrue);
    expect(categoryRevision.value, budgets + 1);
    expect(find.text(strings.budgetSharingFailed), findsOneWidget);
    expect(find.text(strings.budgetSharingNoMembers), findsNothing);

    server.intercept = (_) => null;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text(strings.budgetSharingFailed), findsNothing);
    expect(find.text('Ben'), findsOneWidget);
  });

  testWidgets('shares the personal budget once there are personal budgets', (tester) async {
    server.switchPreviewOn();
    await pump(tester);
    expect(find.text(strings.budgetSharing), findsNothing);
    expect(find.text(strings.householdBudget), findsNothing);

    await flip(tester, strings.personalBudgets);
    expect(find.text(strings.householdBudget), findsOneWidget);
    expect(find.text(strings.budgetSharing), findsOneWidget);
    expect(find.text(strings.noAccess), findsOneWidget);

    await choose(tester, 'Ben', strings.mayEdit);
    expect(find.text(strings.mayEdit), findsOneWidget);
    await choose(tester, 'Ben', strings.noAccess);
    expect(find.text(strings.noAccess), findsOneWidget);
    expect(server.writes, [
      householdChange({'personal_budgets': true}),
      ['PATCH', 'budget_shares/ben', {'permission': 'read_write'}],
      ['PATCH', 'budget_shares/ben', {'permission': null}],
    ]);

    await flip(tester, strings.personalBudgets);
    expect(find.text(strings.budgetSharing), findsNothing);
  });

  testWidgets('says when there is nobody to share the budget with', (tester) async {
    server
      ..switchPreviewOn()
      ..household = {...server.household, 'personal_budgets': true}
      ..shares = [];
    await pump(tester);

    expect(find.text(strings.budgetSharingNoMembers), findsOneWidget);
  });

  group('currencies', () {
    Future<void> open(WidgetTester tester) async {
      await pump(tester);
      await tester.tap(find.text(strings.additionalCurrencies));
      await tester.pumpAndSettle();
    }

    CheckboxListTile rowOf(WidgetTester tester, String code) =>
        tester.widget(find.widgetWithText(CheckboxListTile, code));

    testWidgets('chooses them, with the base currency first and fixed', (tester) async {
      await open(tester);
      final codes = [
        for (final row in tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile)))
          (row.title as Text?)?.data,
      ];
      expect(codes, ['EUR', 'CHF', 'USD']);
      expect(rowOf(tester, 'EUR').onChanged, isNull);

      await tester.enterText(find.byType(TextField), 'franc');
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsOneWidget);
      await tester.tap(find.text('CHF'));
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('USD'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(server.writes, [householdChange({'enabled_currencies': ['EUR', 'CHF']})]);
      expect(find.text(strings.household), findsWidgets);
      expect(find.text('1 selected'), findsOneWidget);
    });

    testWidgets('selects all or only the base currency', (tester) async {
      await open(tester);

      await tester.tap(find.text(strings.selectAll));
      await tester.pump();
      expect(rowOf(tester, 'CHF').value, isTrue);
      await tester.tap(find.text(strings.baseCurrencyOnly));
      await tester.pump();
      expect(rowOf(tester, 'USD').value, isFalse);
      expect(rowOf(tester, 'EUR').value, isTrue);
    });

    testWidgets('says that nothing was found', (tester) async {
      await open(tester);
      expect(find.text(strings.nothingFound), findsNothing);

      await tester.enterText(find.byType(TextField), 'doubloon');
      await tester.pumpAndSettle();

      expect(find.text(strings.nothingFound), findsOneWidget);
    });

    testWidgets('asks before edits are lost and keeps them when saving fails', (tester) async {
      await open(tester);
      await tester.tap(find.text('CHF'));
      await tester.pump();
      server.intercept =
          (_) => jsonResponse({'error': 'validation_failed', 'message': 'No way'}, 422);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expectErrorInSaveBar(tester, 'No way');
      expect(rowOf(tester, 'CHF').value, isTrue);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(strings.discardQuestion), findsOneWidget);
    });
  });

  for (final locale in const [Locale('en'), Locale('de')]) {
    testWidgets('fits a small phone with large text in $locale', (tester) async {
      server
        ..switchPreviewOn()
        ..household = {...server.household, 'personal_budgets': true};
      await server.pump(
        tester,
        HouseholdSettingsScreen(store: server.store),
        locale: locale,
        size: const Size(320, 8000),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(SwitchListTile), findsNWidgets(5));

      await tester.tap(find.text(AccountSettingsStrings(locale).additionalCurrencies));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(CheckboxListTile), findsNWidgets(3));
    });
  }
}
