import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_form_screen.dart';
import 'package:sure_mobile/fork/category_picker_sheet.dart';
import 'package:sure_mobile/fork/category_tile.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/taps.dart';
import 'support/app_fonts.dart';
import 'support/phone_harness.dart';
import 'support/transfer_fixtures.dart';

void main() {
  final food = Category(id: 'food', name: 'Food', color: '#4da568');
  final bakery = Category(id: 'bakery', name: 'Bakery', parent: food);
  final travel = Category(id: 'travel', name: 'Travel');

  late Future<CategoryChoice?> choice;
  late FakeConnectivity connectivity;

  setUpAll(loadAppFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    connectivity = FakeConnectivity();
  });

  Future<void> openPicker(
    WidgetTester tester, {
    List<Category>? categories,
    String? selectedCategoryId,
    bool offersUncategorized = true,
    bool offersNew = true,
    String? title,
    String? uncategorizedLabel,
    double textScale = 1,
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: FakeAuthProvider()),
          ChangeNotifierProvider<ConnectivityService>.value(value: connectivity),
          ChangeNotifierProvider<CategoriesProvider>.value(value: FakeCategoriesProvider([])),
          ChangeNotifierProvider<TransactionsProvider>.value(value: FakeTransactionsProvider([])),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            child: child ?? const SizedBox(),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  choice = showCategoryPicker(
                    context,
                    categories: categories ?? [travel, bakery, food],
                    selectedCategoryId: selectedCategoryId,
                    offersUncategorized: offersUncategorized,
                    offersNew: offersNew,
                    title: title,
                    uncategorizedLabel: uncategorizedLabel,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tapTile(WidgetTester tester, String name) async {
    await tester.tap(find.widgetWithText(CategoryTile, name).last);
    await tester.pumpAndSettle();
  }

  Set<String> selectedTiles(WidgetTester tester) => {
        for (final tile in tester.widgetList<CategoryTile>(find.byType(CategoryTile)))
          if (tile.selected) tile.category?.id ?? 'uncategorized',
      };

  testWidgets('a category without subcategories is picked directly', (tester) async {
    await openPicker(tester);
    await tapTile(tester, 'Travel');

    expect((await choice)?.categoryId, 'travel');
    expect(find.text('open'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
  });

  group('a parent', () {
    testWidgets('opens its subcategories, which can be picked', (tester) async {
      await openPicker(tester);
      expect(find.text('Bakery'), findsNothing);
      await tapTile(tester, 'Food');
      await tapTile(tester, 'Bakery');

      expect((await choice)?.categoryId, 'bakery');
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('can be picked itself', (tester) async {
      await openPicker(tester);
      await tapTile(tester, 'Food');
      await tapTile(tester, 'Food');

      expect((await choice)?.categoryId, 'food');
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('leads back to all categories when nothing below it is picked', (tester) async {
      await openPicker(tester);
      await tapTile(tester, 'Food');
      expect(find.byType(BottomSheet), findsNWidgets(2));

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tapTile(tester, 'Travel');

      expect((await choice)?.categoryId, 'travel');
    });
  });

  group('marks', () {
    testWidgets('the current category', (tester) async {
      await openPicker(tester, selectedCategoryId: 'travel');
      expect(selectedTiles(tester), {'travel'});
    });

    testWidgets('the way to the current subcategory', (tester) async {
      await openPicker(tester, selectedCategoryId: 'bakery');
      expect(selectedTiles(tester), {'food'});

      await tapTile(tester, 'Food');
      expect(
        tester.widget<CategoryTile>(find.widgetWithText(CategoryTile, 'Bakery')).selected,
        isTrue,
      );
      expect(
        tester.widget<CategoryTile>(find.widgetWithText(CategoryTile, 'Food').last).selected,
        isFalse,
      );
    });

    testWidgets('Uncategorized without a current category', (tester) async {
      await openPicker(tester);
      expect(selectedTiles(tester), {'uncategorized'});
    });

    testWidgets('it for screen readers too', (tester) async {
      final semantics = tester.ensureSemantics();
      await openPicker(tester, selectedCategoryId: 'travel');

      expect(
        tester.getSemantics(find.widgetWithText(CategoryTile, 'Travel')),
        containsSemantics(label: 'Travel', isButton: true, isSelected: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.widgetWithText(CategoryTile, 'Food')),
        containsSemantics(label: 'Food', isButton: true, isSelected: false, hasTapAction: true),
      );
      semantics.dispose();
    });
  });

  group('Uncategorized', () {
    testWidgets('is a choice, not a cancel', (tester) async {
      await openPicker(tester);
      await tapTile(tester, 'Uncategorized');

      final picked = await choice;
      expect(picked, isNotNull);
      expect(picked?.categoryId, isNull);
    });

    testWidgets('can be left out', (tester) async {
      await openPicker(tester, offersUncategorized: false);

      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Uncategorized'), findsNothing);
    });
  });

  testWidgets('title and empty tile can say what the choice means', (tester) async {
    await openPicker(tester, title: 'Choose parent category', uncategorizedLabel: 'None');
    expect(find.text('Choose parent category'), findsOneWidget);
    expect(find.text('Choose category'), findsNothing);
    expect(find.text('Uncategorized'), findsNothing);

    await tapTile(tester, 'None');
    final picked = await choice;
    expect(picked, isNotNull);
    expect(picked?.category, isNull);
  });

  group('the search', () {
    Future<void> search(WidgetTester tester, String query) async {
      await tester.enterText(find.byType(TextField), query);
      await tester.pump();
    }

    testWidgets('finds a subcategory and names its parent', (tester) async {
      await openPicker(tester);
      await search(tester, ' BAK ');
      expect(find.byType(CategoryTile), findsOneWidget);
      expect(find.text('Food'), findsOneWidget);
      await tapTile(tester, 'Bakery');

      expect((await choice)?.categoryId, 'bakery');
    });

    testWidgets('picks a parent directly', (tester) async {
      await openPicker(tester);
      await search(tester, 'food');
      expect(find.byType(CategoryTile), findsNWidgets(2));
      await tester.tap(find.byType(CategoryTile).first);
      await tester.pumpAndSettle();

      expect((await choice)?.categoryId, 'food');
    });

    testWidgets('says when nothing matches', (tester) async {
      await openPicker(tester);
      expect(find.text('No categories found'), findsNothing);
      await search(tester, 'nothing like it');

      expect(find.text('No categories found'), findsOneWidget);
      expect(find.byType(CategoryTile), findsNothing);
      expect(find.byType(NewCategoryTile), findsOneWidget);
    });
  });

  testWidgets('a subcategory stays available without its parent', (tester) async {
    await openPicker(tester, categories: [bakery]);
    await tapTile(tester, 'Bakery');

    expect((await choice)?.categoryId, 'bakery');
  });

  testWidgets('subcategories of one name are told apart by parents that cannot be picked',
      (tester) async {
    await openPicker(
      tester,
      categories: [
        Category(id: 'food-other', name: 'Other', parent: food),
        Category(id: 'travel-other', name: 'Other', parent: travel),
      ],
    );
    final others = find.widgetWithText(CategoryTile, 'Other');
    expect(others, findsNWidgets(2));
    for (final parent in ['Food', 'Travel']) {
      expect(find.descendant(of: others, matching: find.text(parent)), findsOneWidget);
    }

    await tester.tap(find.widgetWithText(CategoryTile, 'Travel'));
    await tester.pumpAndSettle();
    expect((await choice)?.categoryId, 'travel-other');
  });

  testWidgets('dismissing the sheet returns nothing', (tester) async {
    await openPicker(tester);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(await choice, isNull);
  });

  group('the grid', () {
    int columns(WidgetTester tester) {
      final tiles = find.byType(CategoryTile);
      final firstTop = tester.getTopLeft(tiles.first).dy;
      return tiles.evaluate().where((tile) {
        final box = tile.renderObject! as RenderBox;
        return box.localToGlobal(Offset.zero).dy == firstTop;
      }).length;
    }

    final many = [for (var i = 0; i < 20; i++) Category(id: '$i', name: 'Insurance $i')];

    testWidgets('has four columns on a phone', (tester) async {
      usePhone(tester);
      await openPicker(tester, categories: many);
      expect(columns(tester), 4);
    });

    testWidgets('has more columns on a wide screen', (tester) async {
      await openPicker(tester, categories: many);
      expect(columns(tester), 6);
    });

    testWidgets('has fewer columns with large text, and nothing overflows', (tester) async {
      usePhone(tester);
      await openPicker(tester, categories: many, textScale: 2);
      expect(columns(tester), 3);
      expect(tester.takeException(), isNull);

      usePhone(tester, keyboardHeight: 300);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps a long name on one line and shows it on a long press', (tester) async {
      const longName = 'Household insurance and liability';
      usePhone(tester);
      await openPicker(tester, categories: [food, Category(id: 'long', name: longName)]);

      expect(
        tester.getSize(find.text(longName)).height,
        tester.getSize(find.text('Food')).height,
      );
      expect(tester.takeException(), isNull);
      await tester.longPress(controlAround(find.text(longName)));
      await tester.pumpAndSettle();
      expect(find.text(longName), findsNWidgets(2));
    });
  });

  group('a new category', () {
    testWidgets('can be picked right away', (tester) async {
      usePhone(tester);
      final client = MockClient((request) async {
        final body = request.method == 'POST'
            ? {'id': 'hobby', 'name': 'Hobby', 'color': '#4da568', 'icon': 'music'}
            : {'categories': <Object>[]};
        return http.Response(jsonEncode(body), 200);
      });
      await openPicker(tester);

      await http.runWithClient(() async {
        await tester.tap(find.byTooltip('New category'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).first, 'Hobby');
        await tester.ensureVisible(find.text('Save'));
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
      }, () => client);

      expect(find.byType(CategoryFormScreen), findsNothing);
      await tapTile(tester, 'Hobby');
      expect((await choice)?.categoryId, 'hobby');
    });

    testWidgets('can be left out', (tester) async {
      await openPicker(tester, offersNew: false);
      expect(find.byType(NewCategoryTile), findsNothing);

      await tester.enterText(find.byType(TextField), 'nothing like it');
      await tester.pump();
      expect(find.byType(NewCategoryTile), findsNothing);
    });

    for (final closesPicker in [false, true]) {
      final where = closesPicker ? 'on the page' : 'above the sheet';
      testWidgets('that fails after leaving the form is reported $where', (tester) async {
        final answer = Completer<http.Response>();
        await openPicker(tester);
        await http.runWithClient(() async {
          await tester.tap(find.byTooltip('New category'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextFormField).first, 'Hobby');
          await tester.ensureVisible(find.text('Save'));
          await tester.tap(find.text('Save'));
          await tester.pump();
        }, () => MockClient((_) => answer.future));
        await tester.pageBack();
        await tester.pumpAndSettle();
        if (closesPicker) {
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();
        }
        answer.complete(http.Response(jsonEncode({'error': 'x', 'message': 'Name taken'}), 422));
        await tester.pumpAndSettle();

        final place = find.byType(closesPicker ? SnackBar : AlertDialog);
        expect(find.descendant(of: place, matching: find.text('Name taken')), findsOneWidget);
        expect(find.text('Name taken').hitTestable(), findsOneWidget);
      });
    }

    testWidgets('is explained to need a connection while offline', (tester) async {
      connectivity.isOnline = false;
      await openPicker(tester, locale: const Locale('de'));
      await tester.tap(find.byTooltip('Neue Kategorie'));
      await tester.pumpAndSettle();
      expect(
        find.text('Zum Anlegen einer Kategorie brauchst du eine Verbindung.'),
        findsOneWidget,
      );
      expect(find.byType(CategoryFormScreen), findsNothing);

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tapTile(tester, 'Travel');
      expect((await choice)?.categoryId, 'travel');
    });
  });
}
