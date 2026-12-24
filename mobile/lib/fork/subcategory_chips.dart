import 'package:flutter/material.dart';

import '../models/category.dart' as models;
import '../theme/sure_spacing.dart';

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
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(SureSpacing.xl, SureSpacing.md, SureSpacing.xl, 0),
      child: Row(
        spacing: SureSpacing.md,
        children: [
          for (final subcategory in subcategories)
            _InViewWhenSelected(
              key: ValueKey(subcategory.id),
              isSelected: subcategory.id == selected.id,
              child: ChoiceChip(
                label: Text(subcategory.name),
                selected: subcategory.id == selected.id,
                onSelected: select == null
                    ? null
                    : (isSelected) => select(isSelected ? subcategory : parent),
              ),
            ),
        ],
      ),
    );
  }
}

/// Scrolls the row to [child] once that is selected.
class _InViewWhenSelected extends StatefulWidget {
  final bool isSelected;
  final Widget child;

  const _InViewWhenSelected({super.key, required this.isSelected, required this.child});

  @override
  State<_InViewWhenSelected> createState() => _InViewWhenSelectedState();
}

class _InViewWhenSelectedState extends State<_InViewWhenSelected> {
  @override
  void initState() {
    super.initState();
    if (widget.isSelected) _scrollIntoView();
  }

  @override
  void didUpdateWidget(_InViewWhenSelected oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isSelected && !oldWidget.isSelected) _scrollIntoView();
  }

  void _scrollIntoView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chip = context.findRenderObject();
      if (chip == null) return;
      // Not Scrollable.ensureVisible, which would scroll the page as well
      final row = Scrollable.of(context).position;
      row.ensureVisible(chip, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      row.ensureVisible(chip, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
