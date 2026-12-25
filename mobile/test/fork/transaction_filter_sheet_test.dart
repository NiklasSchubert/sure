import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/transaction_filter.dart';
import 'package:sure_mobile/fork/transaction_filter_sheet.dart';
import 'package:sure_mobile/fork/transactions_app_bar.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/taps.dart';
import 'support/app_fonts.dart';
import 'support/phone_harness.dart';

void main() {
  final options = FilterOptions(
    accountNamesById: const {'checking': 'Checking', 'card': 'Card'},
    categories: [Category(id: 'food', name: 'Food')],
    tagNamesById: const {'trip': 'Trip'},
  );

  Future<Future<TransactionFilter?>> openSheet(
    WidgetTester tester, {
    TransactionFilter current = TransactionFilter.none,
    FilterOptions? sheetOptions,
    Locale? locale,
  }) async {
    late Future<TransactionFilter?> result;
    await tester.pumpWidget(
      MaterialApp(
        theme: SureTheme.light,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              result = showTransactionFilterSheet(context, current: current, options: sheetOptions ?? options);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('Apply returns the edited draft', (tester) async {
    final result = await openSheet(tester);

    await tester.tap(find.text('Expense'));
    await tester.tap(find.text('Card'));
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    final filter = await result;
    expect(filter?.types, {TransactionType.expense});
    expect(filter?.accountIds, {'card'});
    expect(filter?.activeCount, 2);
  });

  group('categories', () {
    final food = Category(id: 'food', name: 'Food');
    final groceries = Category(id: 'groceries', name: 'Groceries', parent: food);
    final rent = Category(id: 'rent', name: 'Rent');
    final withSubcategories = FilterOptions(
      accountNamesById: const {},
      categories: [groceries, rent, food],
      tagNamesById: const {},
    );

    testWidgets('lists only top-level categories until one is tapped', (tester) async {
      await openSheet(tester, sheetOptions: withSubcategories);

      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Groceries'), findsNothing);
      expect(find.text('Include subcategories'), findsNothing);

      await tapControl(tester, find.text('Food'));
      await tester.pump();

      expect(find.text('Groceries'), findsOneWidget);
      expect(find.text('Include subcategories'), findsOneWidget);
    });

    testWidgets('a parent can exclude its subcategories', (tester) async {
      final result = await openSheet(tester, sheetOptions: withSubcategories);

      await tapControl(tester, find.text('Food'));
      await tester.pump();
      await tester.ensureVisible(find.text('Include subcategories'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Include subcategories'));
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      final filter = await result;
      expect(filter?.categoryIds, {'food'});
      expect(filter?.includeSubcategories, isFalse);
    });

    testWidgets('a subcategory is picked from the second row', (tester) async {
      final result = await openSheet(tester, sheetOptions: withSubcategories);

      await tapControl(tester, find.text('Food'));
      await tester.pump();
      await tapControl(tester, find.text('Food'));
      await tester.pump();
      await tester.ensureVisible(find.text('Groceries'));
      await tester.pump();
      await tapControl(tester, find.text('Groceries'));
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      final filter = await result;
      expect(filter?.categoryIds, {'groceries'});
      expect(filter?.includeSubcategories, isTrue);
    });

    testWidgets('an account screen hides the accounts section', (tester) async {
      await openSheet(tester, sheetOptions: withSubcategories);

      expect(find.text('Accounts'), findsNothing);
      expect(find.text('Categories'), findsOneWidget);
    });
  });

  testWidgets('Reset returns an empty filter', (tester) async {
    final result = await openSheet(
      tester,
      current: const TransactionFilter(accountIds: {'card'}, pendingOnly: true),
    );

    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();

    final filter = await result;
    expect(filter?.isEmpty, isTrue);
  });

  for (final (textScale, isStacked) in [(1.0, false), (2.0, true)]) {
    testWidgets('no button text breaks inside a word at $textScale x', (tester) async {
      await loadAppFonts();
      usePhone(tester);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openSheet(tester, locale: const Locale('de'));

      final reset = tester.getRect(find.widgetWithText(OutlinedButton, 'Zurücksetzen'));
      final apply = tester.getRect(find.widgetWithText(FilledButton, 'Anwenden'));
      expect(reset.height, apply.height);
      if (isStacked) {
        expect(apply.top, greaterThan(reset.bottom));
      } else {
        expect(apply.top, reset.top);
        expect(apply.width, reset.width);
        expect(apply.right, phoneSize.width - 16);
      }
    });
  }

  testWidgets('a chip per active group clears only its group', (tester) async {
    var filter = const TransactionFilter(
      accountIds: {'checking'},
      types: {TransactionType.income},
    );

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: ActiveFilterBar(
              filter: filter,
              options: options,
              onClear: (group) => setState(() => filter = filter.clear(group)),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Checking'), findsOneWidget);
    expect(find.text('Income'), findsOneWidget);

    final checkingChip = find.ancestor(of: find.text('Checking'), matching: find.byType(InputChip));
    await tester.tap(find.descendant(of: checkingChip, matching: find.byType(Icon)));
    await tester.pump();

    expect(find.text('Checking'), findsNothing);
    expect(find.text('Income'), findsOneWidget);
    expect(filter.activeGroups, [FilterGroup.type]);
  });

  for (final (locale, name) in [
    (const Locale('en'), 'Remove filter: Checking'),
    (const Locale('de'), 'Filter entfernen: Checking'),
  ]) {
    testWidgets('a chip clears its filter and says so in ${locale.languageCode}', (tester) async {
      final cleared = <FilterGroup>[];
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ActiveFilterBar(
              filter: const TransactionFilter(accountIds: {'checking'}),
              options: options,
              onClear: cleared.add,
            ),
          ),
        ),
      );
      final chip = find.bySemanticsLabel(name);
      expect(tester.getSemantics(chip), containsSemantics(label: name, hasTapAction: true));

      await tester.tap(find.text('Checking'));
      expect(cleared, [FilterGroup.accounts]);
    });
  }

  testWidgets('the app bar shows the filter chips instead of the month tabs', (tester) async {
    Widget appBar({required bool showMonthTabs}) => MaterialApp(
          home: DefaultTabController(
            length: 1,
            child: Scaffold(
              appBar: TransactionsAppBar(
                isSearching: false,
                searchController: TextEditingController(),
                searchFocus: FocusNode(),
                onQueryChanged: (_) {},
                onToggleSearch: () {},
                monthTabs: const TabBar(tabs: [Tab(text: 'Nov')]),
                showMonthTabs: showMonthTabs,
                filterBar: ActiveFilterBar(
                  filter: const TransactionFilter(pendingOnly: true),
                  options: options,
                  onClear: (_) {},
                ),
              ),
            ),
          ),
        );

    await tester.pumpWidget(appBar(showMonthTabs: false));
    expect(find.text('Pending only'), findsOneWidget);
    expect(find.text('Nov'), findsNothing);

    await tester.pumpWidget(appBar(showMonthTabs: true));
    expect(find.text('Nov'), findsOneWidget);
    expect(find.text('Pending only'), findsNothing);
  });
}
