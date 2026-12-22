import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_picker_sheet.dart';
import 'package:sure_mobile/models/category.dart';

void main() {
  final food = Category(id: 'food', name: 'Food');

  Future<Future<CategoryChoice?>> openPicker(
    WidgetTester tester, {
    List<Category>? categories,
    bool offersUncategorized = true,
  }) async {
    late Future<CategoryChoice?> choice;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              choice = showCategoryPicker(
                context,
                categories: categories ?? [food],
                selectedCategoryId: 'food',
                offersUncategorized: offersUncategorized,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return choice;
  }

  testWidgets('picking a category returns it', (tester) async {
    final choice = await openPicker(tester);

    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();

    expect((await choice)?.categoryId, 'food');
  });

  testWidgets('picking Uncategorized is a choice, not a cancel', (
    tester,
  ) async {
    final choice = await openPicker(tester);

    await tester.tap(find.text('Uncategorized'));
    await tester.pumpAndSettle();

    final picked = await choice;
    expect(picked, isNotNull);
    expect(picked?.categoryId, isNull);
  });

  testWidgets('Uncategorized can be left out', (tester) async {
    await openPicker(tester, offersUncategorized: false);

    expect(find.text('Food'), findsOneWidget);
    expect(find.text('Uncategorized'), findsNothing);
  });

  testWidgets('a subcategory stays available without its parent', (tester) async {
    final choice = await openPicker(
      tester,
      categories: [Category(id: 'groceries', name: 'Groceries', parent: food)],
    );

    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();

    expect((await choice)?.categoryId, 'groceries');
  });

  testWidgets('dismissing the sheet returns nothing', (tester) async {
    final choice = await openPicker(tester);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(await choice, isNull);
  });
}
