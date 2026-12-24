import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/category_tile.dart';
import 'package:sure_mobile/models/category.dart';

void main() {
  final food = Category(id: 'food', name: 'Food', color: '#4da568');

  Future<BorderSide> borderOf(
    WidgetTester tester,
    Category? category, {
    required bool selected,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: CategoryTile(category: category, selected: selected, onTap: () {}),
        ),
      ),
    );
    final frames = tester
        .widgetList<DecoratedBox>(
          find.ancestor(of: find.byType(CategoryAvatar), matching: find.byType(DecoratedBox)),
        )
        .where((box) => box.position == DecorationPosition.foreground);
    final decoration = frames.single.decoration as BoxDecoration;
    return (decoration.border! as Border).top;
  }

  for (final (name, category) in [('a category', food), ('Uncategorized', null)]) {
    testWidgets('$name has a visible border only while selected', (tester) async {
      final selected = await borderOf(tester, category, selected: true);
      expect(selected.width, 3);
      expect(selected.color.a, 1);

      final unselected = await borderOf(tester, category, selected: false);
      expect(unselected.color.a, 0);
    });
  }
}
