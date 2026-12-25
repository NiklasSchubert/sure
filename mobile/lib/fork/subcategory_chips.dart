import 'package:flutter/material.dart';

import '../models/category.dart' as models;
import '../theme/sure_spacing.dart';
import 'chip_row.dart';

/// The subcategories beside or below [selected], in one row. Tapping the
/// selected one goes back to its parent. Empty when there are none.
class SubcategoryChips extends StatelessWidget {
  final List<models.Category> categories;
  final models.Category selected;

  /// Null while the category cannot be changed.
  final ValueChanged<models.Category>? onSelected;

  const SubcategoryChips({
    super.key,
    required this.categories,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final givenParent = selected.parent ?? selected;
    final parent =
        categories.where((category) => category.id == givenParent.id).firstOrNull ?? givenParent;
    final subcategories = categories
        .where((category) => category.parent?.id == parent.id)
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (subcategories.isEmpty) return const SizedBox.shrink();

    final select = onSelected;
    return ChipRow(
      padding: const EdgeInsets.fromLTRB(SureSpacing.xl, SureSpacing.md, SureSpacing.xl, 0),
      chips: [
        for (final subcategory in subcategories)
          RowChip(
            id: subcategory.id,
            label: subcategory.name,
            isSelected: subcategory.id == selected.id,
            onSelected: select == null
                ? null
                : (isSelected) => select(isSelected ? subcategory : parent),
          ),
      ],
    );
  }
}
