import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/split_category_field.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/ink.dart';
import '../support/taps.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final food = models.Category(id: 'food', name: 'Food', color: '#4da568', icon: 'utensils');
  final home = models.Category(id: 'home', name: 'Home', color: '#db5a54', icon: 'house');
  late List<String?> picked;
  late FakeCategoriesProvider provider;

  Future<void> pump(WidgetTester tester, {required String? categoryId, bool canPick = true}) async {
    picked = [];
    var selected = categoryId;
    await tester.pumpWidget(
      ChangeNotifierProvider<CategoriesProvider>.value(
        value: provider = FakeCategoriesProvider([])..categories = [food, home],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: StatefulBuilder(
                builder: (_, setState) => SplitCategoryField(
                  categoryId: selected,
                  onPicked: canPick
                      ? (id) {
                          picked.add(id);
                          setState(() => selected = id);
                        }
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inField(Finder finder) =>
      find.descendant(of: find.byType(SplitCategoryField), matching: finder);

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.byType(SplitCategoryField));
    await tester.pumpAndSettle();
  }

  models.Category? shownTile(WidgetTester tester) =>
      tester.widget<CategoryAvatar>(inField(find.byType(CategoryAvatar))).category;

  testWidgets('shows the name and the tile of what is picked in the sheet', (tester) async {
    await pump(tester, categoryId: 'food');
    expect(inField(find.text('Food')), findsOneWidget);
    expect(shownTile(tester), food);

    await openSheet(tester);
    await tapControl(tester, find.text('Home'));
    await tester.pumpAndSettle();
    expect(picked, ['home']);
    expect(inField(find.text('Home')), findsOneWidget);
    expect(shownTile(tester), home);

    await openSheet(tester);
    await tapControl(tester, find.text('Uncategorized'));
    await tester.pumpAndSettle();
    expect(picked, ['home', null]);
    expect(inField(find.text('(uncategorized)')), findsOneWidget);
    expect(shownTile(tester), isNull);
  });

  testWidgets('a category that is not known stays when the sheet is dismissed', (tester) async {
    await pump(tester, categoryId: 'archived');
    expect(inField(find.text('Current category')), findsOneWidget);

    await openSheet(tester);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(picked, isEmpty);
    expect(inField(find.text('Current category')), findsOneWidget);
  });

  testWidgets('keeps the picked name while the categories load again', (tester) async {
    await pump(tester, categoryId: 'food');
    await openSheet(tester);
    await tapControl(tester, find.text('Home'));
    await tester.pumpAndSettle();

    provider
      ..categories = []
      ..finishLoading();
    await tester.pumpAndSettle();
    expect(inField(find.text('Home')), findsOneWidget);
    expect(shownTile(tester), home);
  });

  testWidgets('opens nothing while nothing can be picked', (tester) async {
    await pump(tester, categoryId: 'food', canPick: false);
    await openSheet(tester);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('shows its ink in the shape of the field', (tester) async {
    await pump(tester, categoryId: 'food');
    final field = tester.getRect(find.byType(InputDecorator));
    await expectInk(tester, position: field.centerLeft + const Offset(80, 0), shape: field);
  });
}
