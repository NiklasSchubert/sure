import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/budget.dart';
import 'package:sure_mobile/widgets/budget_category_row.dart';

import '../support/budget_fixtures.dart';

void main() {
  testWidgets('a budget line shows the icon and color of its category', (tester) async {
    final json = budgetCategoryJson(id: 'bc', categoryId: 'cat', name: 'Food', color: '#4da568');
    final category = {...json['category'] as Map<String, dynamic>, 'lucide_icon': 'pizza'};

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Material(
          child: BudgetCategoryRow(
            budgetCategory: BudgetCategory.fromJson({...json, 'category': category}),
            hideAmounts: false,
          ),
        ),
      ),
    );

    final tile = tester.widget<CategoryIconTile>(find.byType(CategoryIconTile));
    expect(tile.iconName, 'pizza');
    expect(tile.color, const Color(0xFF4DA568));
    expect(find.text('F'), findsNothing);
  });
}
