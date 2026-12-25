import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/category_field.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/theme/sure_theme.dart';

void main() {
  final food = models.Category(id: 'food', name: 'Food', color: '#4da568', icon: 'utensils');

  for (final (state, category, noneLabel, unknownName, text, hasTile) in [
    ('a chosen category', food, 'None', null, 'Food', true),
    ('the choice of none', null, 'None', null, 'None', true),
    ('a category that is not known', null, 'None', 'Archived', 'Archived', false),
    ('nothing chosen where one is needed', null, null, null, 'Choose category', false),
  ]) {
    testWidgets('shows $state', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SureTheme.light,
          home: Scaffold(
            body: CategoryField(
              label: 'Category',
              category: category,
              noneLabel: noneLabel,
              unknownName: unknownName,
              onTap: () {},
            ),
          ),
        ),
      );

      expect(find.text(text), findsOneWidget);
      final tiles = tester.widgetList<CategoryAvatar>(find.byType(CategoryAvatar));
      expect(tiles.map((tile) => tile.category), hasTile ? [category] : isEmpty);
    });
  }
}
