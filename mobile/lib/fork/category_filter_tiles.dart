import 'package:flutter/material.dart';

import '../models/category.dart' as models;
import 'category_avatar.dart';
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

  List<models.Category> _childrenOf(String parentId) {
    final children = widget.categories.where((c) => c.parent?.id == parentId).toList()
      ..sort(_byName);
    return children;
  }

  static int _byName(models.Category a, models.Category b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());

  void _toggle(String id) {
    final selected = widget.selectedIds;
    final next = selected.contains(id) ? selected.difference({id}) : {...selected, id};
    widget.onSelectionChanged(next);
  }

  void _tapParent(models.Category parent) {
    _toggle(parent.id);
    final hasChildren = _childrenOf(parent.id).isNotEmpty;
    setState(() => _openParentId = hasChildren ? parent.id : null);
  }

  @override
  Widget build(BuildContext context) {
    final strings = CategoryStrings.of(context);
    final parents = widget.categories.where((c) => c.parent == null).toList()..sort(_byName);
    final openParentId = _openParentId;
    final openChildren = openParentId == null ? const <models.Category>[] : _childrenOf(openParentId);
    final anySelectedParentHasChildren =
        widget.selectedIds.any((id) => _childrenOf(id).isNotEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TileRow(
          children: [
            _CategoryTile(
              category: null,
              label: strings.uncategorized,
              selected: widget.selectedIds.contains(TransactionFilter.uncategorizedId),
              onTap: () => _toggle(TransactionFilter.uncategorizedId),
            ),
            for (final parent in parents)
              _CategoryTile(
                category: parent,
                label: parent.name,
                selected: widget.selectedIds.contains(parent.id),
                onTap: () => _tapParent(parent),
              ),
          ],
        ),
        if (openChildren.isNotEmpty)
          _TileRow(
            children: [
              for (final child in openChildren)
                _CategoryTile(
                  category: child,
                  label: child.name,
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

class _TileRow extends StatelessWidget {
  static const _height = 96.0;

  final List<Widget> children;

  const _TileRow({required this.children});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _height,
      child: ListView(scrollDirection: Axis.horizontal, children: children),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  static const _width = 76.0;
  static const _avatarSize = 44.0;

  final models.Category? category;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _CategoryTile({
    required this.category,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ringColor = selected ? theme.colorScheme.primary : Colors.transparent;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: _width,
        child: Column(
          children: [
            const SizedBox(height: 4),
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: ringColor, width: 2),
              ),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: CategoryAvatar(category: category, size: _avatarSize),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: selected ? FontWeight.w600 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
