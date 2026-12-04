import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_filter_tiles.dart';
import 'package:sure_mobile/models/category.dart';

void main() {
  testWidgets('a name too long for its tile stays on one line', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CategoryFilterTiles(
            categories: [Category(id: 'food', name: 'Food')],
            selectedIds: const {},
            includeSubcategories: false,
            onSelectionChanged: (_) {},
            onIncludeSubcategoriesChanged: (_) {},
          ),
        ),
      ),
    );

    final shortLabelHeight = tester.getSize(find.text('Food')).height;
    final longLabelHeight = tester.getSize(find.text('Uncategorized')).height;

    expect(longLabelHeight, shortLabelHeight);
  });
}
