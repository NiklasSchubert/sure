import 'package:flutter/material.dart';

import '../models/category.dart' as models;
import 'category_hierarchy.dart';
import 'category_tile.dart';
import 'strings/category_strings.dart';
import 'transaction_filter.dart';

/// Cashew-style category picker: one scrolling row of top-level categories,
/// and below it the subcategories of the parent tapped last.
class CategoryFilterTiles extends StatefulWidget {
  final List<models.Category> categories;
  final Set<String> selectedIds;
  final bool includeSubcategories;
  final ValueChanged<Set<String>> onSelectionChanged;
  final ValueChanged<bool> onIncludeSubcategoriesChanged;

  const CategoryFilterTiles({
    super.key,
    required this.categories,
    required this.selectedIds,
    required this.includeSubcategories,
    required this.onSelectionChanged,
    required this.onIncludeSubcategoriesChanged,
  });

  @override
  State<CategoryFilterTiles> createState() => _CategoryFilterTilesState();
}

class _CategoryFilterTilesState extends State<CategoryFilterTiles> {
  String? _openParentId;

  void _toggle(String id) {
    final selected = widget.selectedIds;
    final next = selected.contains(id) ? selected.difference({id}) : {...selected, id};
    widget.onSelectionChanged(next);
  }

  void _tapParent(models.Category parent) {
    _toggle(parent.id);
    final hasChildren = subcategoriesOf(widget.categories, parent).isNotEmpty;
    setState(() => _openParentId = hasChildren ? parent.id : null);
  }

  @override
  Widget build(BuildContext context) {
    final strings = CategoryStrings.of(context);
    final categories = widget.categories;
    final openParent = categories.where((c) => c.id == _openParentId).firstOrNull;
    final openChildren =
        openParent == null ? const <models.Category>[] : subcategoriesOf(categories, openParent);
    final anySelectedParentHasChildren =
        categories.any((c) => widget.selectedIds.contains(c.parent?.id));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TileRow(
          children: [
            _FilterTile(
              category: null,
              selected: widget.selectedIds.contains(TransactionFilter.uncategorizedId),
              onTap: () => _toggle(TransactionFilter.uncategorizedId),
            ),
            for (final parent in topLevelCategories(categories))
              _FilterTile(
                category: parent,
                selected: widget.selectedIds.contains(parent.id),
                onTap: () => _tapParent(parent),
              ),
          ],
        ),
        if (openChildren.isNotEmpty)
          _TileRow(
            children: [
              for (final child in openChildren)
                _FilterTile(
                  category: child,
                  selected: widget.selectedIds.contains(child.id),
                  onTap: () => _toggle(child.id),
                ),
            ],
          ),
        if (anySelectedParentHasChildren)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.includeSubcategories),
            value: widget.includeSubcategories,
            onChanged: widget.onIncludeSubcategoriesChanged,
          ),
      ],
    );
  }
}

/// Builds only the tiles in view, as each loads an icon.
class _TileRow extends StatelessWidget {
  final List<Widget> children;

  const _TileRow({required this.children});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: CategoryTile.heightFor(context, avatarSize: _FilterTile.avatarSize),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemExtent: _FilterTile.width,
        itemCount: children.length,
        itemBuilder: (_, index) => children[index],
      ),
    );
  }
}

class _FilterTile extends StatelessWidget {
  static const width = 76.0;
  static const avatarSize = 56.0;

  final models.Category? category;
  final bool selected;
  final VoidCallback onTap;

  const _FilterTile({required this.category, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return CategoryTile(
      category: category,
      selected: selected,
      avatarSize: avatarSize,
      onTap: onTap,
    );
  }
}
