import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_filter_tiles.dart';
import 'package:sure_mobile/fork/category_tile.dart';
import 'package:sure_mobile/fork/transaction_filter.dart';
import 'package:sure_mobile/models/category.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/taps.dart';
import 'support/app_fonts.dart';

void main() {
  final food = Category(id: 'food', name: 'Food');
  final bakery = Category(id: 'bakery', name: 'Bakery', parent: food);
  final hotel = Category(id: 'hotel', name: 'Hotel', parent: Category(id: 'gone', name: 'Travel'));

  late Set<String> selectedIds;

  setUpAll(loadAppFonts);

  Future<void> pumpTiles(WidgetTester tester, List<Category> categories, {double textScale = 1}) async {
    selectedIds = const {};
    await tester.pumpWidget(
      MaterialApp(
        theme: SureTheme.light,
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          child: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => CategoryFilterTiles(
                categories: categories,
                selectedIds: selectedIds,
                includeSubcategories: false,
                onSelectionChanged: (ids) => setState(() => selectedIds = ids),
                onIncludeSubcategoriesChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a name too long for its tile stays on one line', (tester) async {
    await pumpTiles(tester, [food]);

    final shortLabelHeight = tester.getSize(find.text('Food')).height;
    final longLabelHeight = tester.getSize(find.text('Uncategorized')).height;

    expect(longLabelHeight, shortLabelHeight);
  });

  testWidgets('a parent opens its subcategories, and each can be selected', (tester) async {
    await pumpTiles(tester, [food, bakery]);
    expect(find.text('Bakery'), findsNothing);
    expect(find.text('Include subcategories'), findsNothing);

    await tapControl(tester, find.text('Food'));
    await tester.pump();
    expect(selectedIds, {'food'});
    expect(find.text('Include subcategories'), findsOneWidget);

    await tapControl(tester, find.text('Bakery'));
    await tester.pump();
    expect(selectedIds, {'food', 'bakery'});

    await tapControl(tester, find.text('Food'));
    await tester.pump();
    expect(selectedIds, {'bakery'});
    expect(find.text('Include subcategories'), findsNothing);
  });

  testWidgets('transactions without a category can be selected', (tester) async {
    await pumpTiles(tester, [food]);
    await tapControl(tester, find.text('Uncategorized'));

    expect(selectedIds, {TransactionFilter.uncategorizedId});
  });

  testWidgets('a subcategory stays available without its parent', (tester) async {
    await pumpTiles(tester, [food, hotel]);
    await tapControl(tester, find.text('Hotel'));

    expect(selectedIds, {'hotel'});
  });

  testWidgets('only the tiles in view are built', (tester) async {
    await pumpTiles(tester, [for (var i = 0; i < 40; i++) Category(id: '$i', name: 'Name $i')]);
    expect(find.text('Name 0'), findsOneWidget);
    expect(find.byType(CategoryTile, skipOffstage: false).evaluate().length, lessThan(20));

    await tester.scrollUntilVisible(
      find.text('Name 9'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tapControl(tester, find.text('Name 9'));
    expect(selectedIds, {'9'});
  });

  for (final textScale in [1.0, 1.3, 2.0, 3.0]) {
    testWidgets('no name is cut off at the bottom with text at $textScale', (tester) async {
      await pumpTiles(
        tester,
        [food, Category(id: 'pizza', name: '🍕 Ägypten')],
        textScale: textScale,
      );
      await tapControl(tester, find.text('Food'));
      await tester.pump();

      expect(tester.takeException(), isNull);
      final rowBottom = tester.getBottomLeft(find.byType(ListView)).dy;
      for (final name in ['Food', '🍕 Ägypten']) {
        expect(tester.getBottomLeft(find.text(name)).dy, rowBottom - 4, reason: name);
      }
    });
  }
}
