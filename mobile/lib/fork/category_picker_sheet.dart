import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/category.dart' as models;
import '../services/connectivity_service.dart';
import 'busy.dart';
import 'category_creation.dart';
import 'category_hierarchy.dart';
import 'category_source.dart';
import 'category_tile.dart';
import 'sheet_title.dart';
import 'strings/category_strings.dart';
import 'system_bar_inset.dart';

/// A [category] of null means the user picked "Uncategorized".
class CategoryChoice {
  final models.Category? category;

  /// All that could be chosen from, also those created meanwhile.
  final List<models.Category> categories;

  const CategoryChoice(this.category, {this.categories = const []});

  String? get categoryId => category?.id;
}

/// Completes with null when the sheet is dismissed without a choice. Turn
/// [offersNew] off where not every new category would be a valid choice, and
/// give [title] and [uncategorizedLabel] where the choice means something else.
/// Turn [marksUncategorized] off while nothing was chosen yet. With a [source]
/// the sheet also shows what arrives there while it is open.
/// Without [asksForSubcategory] a parent is picked at once, for a caller that
/// goes on with [showSubcategoryPicker]. [titleAction] sits beside the title.
Future<CategoryChoice?> showCategoryPicker(
  BuildContext context, {
  required List<models.Category> categories,
  String? selectedCategoryId,
  bool offersUncategorized = true,
  bool offersNew = true,
  bool asksForSubcategory = true,
  String? title,
  String? uncategorizedLabel,
  bool marksUncategorized = true,
  CategorySource? source,
  WidgetBuilder? titleAction,
}) {
  return _showTileSheet(
    context,
    _CategoryPickerSheet(
      categories: categories,
      selectedCategoryId: selectedCategoryId,
      offersUncategorized: offersUncategorized,
      offersNew: offersNew,
      asksForSubcategory: asksForSubcategory,
      title: title,
      uncategorizedLabel: uncategorizedLabel,
      marksUncategorized: marksUncategorized,
      source: source,
      titleAction: titleAction,
    ),
  );
}

/// Asks for [parent] itself or one of its subcategories.
Future<CategoryChoice?> showSubcategoryPicker(
  BuildContext context, {
  required models.Category parent,
  required List<models.Category> categories,
  String? selectedCategoryId,
  WidgetBuilder? titleAction,
}) {
  return _showTileSheet(
    context,
    _SubcategorySheet(
      parent: parent,
      subcategories: subcategoriesOf(categories, parent),
      selectedCategoryId: selectedCategoryId,
      titleAction: titleAction,
    ),
  );
}

Future<CategoryChoice?> _showTileSheet(BuildContext context, Widget sheet) {
  return showModalBottomSheet<CategoryChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: sheet,
    ),
  );
}

class _CategoryPickerSheet extends StatefulWidget {
  final List<models.Category> categories;
  final String? selectedCategoryId;
  final bool offersUncategorized;
  final bool offersNew;
  final bool asksForSubcategory;
  final String? title;
  final String? uncategorizedLabel;
  final bool marksUncategorized;
  final CategorySource? source;
  final WidgetBuilder? titleAction;

  const _CategoryPickerSheet({
    required this.categories,
    required this.selectedCategoryId,
    required this.offersUncategorized,
    required this.offersNew,
    required this.asksForSubcategory,
    required this.title,
    required this.uncategorizedLabel,
    required this.marksUncategorized,
    required this.source,
    required this.titleAction,
  });

  @override
  State<_CategoryPickerSheet> createState() => _CategoryPickerSheetState();
}

class _CategoryPickerSheetState extends State<_CategoryPickerSheet> {
  List<models.Category> _added = const [];
  String _query = '';

  List<models.Category> get _categories => _withAdded(
        widget.source?.categories ?? widget.categories,
        _added,
      );

  @override
  void initState() {
    super.initState();
    widget.source?.addListener(_onSourceChanged);
  }

  @override
  void dispose() {
    widget.source?.removeListener(_onSourceChanged);
    super.dispose();
  }

  void _onSourceChanged() => setState(() {});

  void _pick(models.Category? category) {
    final isOpen = ModalRoute.of(context)?.isCurrent ?? false;
    if (!isOpen) return;
    Navigator.of(context).pop(CategoryChoice(category, categories: _categories));
  }

  Future<void> _pickBelow(models.Category parent) async {
    final choice = await showSubcategoryPicker(
      context,
      parent: parent,
      categories: _categories,
      selectedCategoryId: widget.selectedCategoryId,
    );
    if (choice != null && mounted) _pick(choice.category);
  }

  void _createCategory() {
    final isOffline = context.read<ConnectivityService?>()?.isOffline ?? false;
    if (isOffline) {
      _showNotice(CategoryStrings.of(context).creationNeedsConnection);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    openNewCategoryForm(
      context,
      parents: _categories,
      onAdded: _add,
      onFailedAfterLeaving: (reason) {
        final isOpen = mounted && (ModalRoute.of(context)?.isActive ?? false);
        if (isOpen) {
          _showNotice(reason);
        } else {
          messenger.showSnackBar(SnackBar(content: Text(reason)));
        }
      },
    );
  }

  void _add(List<models.Category> added) {
    if (!mounted) return;
    setState(() => _added = _withAdded(_added, added));
  }

  // A snack bar would stay hidden behind the sheet
  void _showNotice(String text) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).okButtonLabel),
          ),
        ],
      ),
    );
  }

  List<Widget> _searchResults(String needle) {
    final matches = orderedByHierarchy(_categories)
        .where((category) => category.displayName.toLowerCase().contains(needle));
    return [
      for (final category in matches)
        CategoryTile(
          category: category,
          showsParent: true,
          selected: category.id == widget.selectedCategoryId,
          onTap: () => _pick(category),
        ),
    ];
  }

  List<Widget> _topLevelTiles() {
    final selectedId = widget.selectedCategoryId;
    final uncategorizedLabel = widget.uncategorizedLabel;
    return [
      if (widget.offersUncategorized)
        CategoryTile(
          // Without a colour and an icon it looks like the tile it stands in for
          category: uncategorizedLabel == null
              ? null
              : models.Category(id: '', name: uncategorizedLabel),
          selected: widget.marksUncategorized && selectedId == null,
          onTap: () => _pick(null),
        ),
      for (final category in topLevelCategories(_categories)) _topLevelTile(category, selectedId),
    ];
  }

  Widget _topLevelTile(models.Category category, String? selectedId) {
    final subcategories = subcategoriesOf(_categories, category);
    final hasSelectedBelow = subcategories.any((c) => c.id == selectedId);
    final asksNext = widget.asksForSubcategory && subcategories.isNotEmpty;
    return CategoryTile(
      category: category,
      showsParent: category.parent != null,
      selected: category.id == selectedId || hasSelectedBelow,
      onTap: () =>
          asksNext ? _pickBelow(category) : _pick(category),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = CategoryStrings.of(context);
    final needle = _query.trim().toLowerCase();
    final isSearching = needle.isNotEmpty;
    final isLoading = widget.source?.isLoading ?? false;
    final tiles = isSearching ? _searchResults(needle) : _topLevelTiles();

    return _TileSheet(
      title: widget.title ?? strings.chooseCategory,
      titleAction: widget.titleAction,
      header: [
        TextField(
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: strings.searchCategories,
          ),
          onChanged: (query) => setState(() => _query = query),
        ),
        if (isLoading)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Center(child: BusySpinner()),
          )
        else if (isSearching && tiles.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(strings.nothingFound, textAlign: TextAlign.center),
          ),
      ],
      tiles: [
        ...tiles,
        // The parents to choose from are not there yet while it loads
        if (widget.offersNew && !isLoading) NewCategoryTile(onTap: _createCategory),
      ],
    );
  }
}

List<models.Category> _withAdded(
  List<models.Category> categories,
  List<models.Category> added,
) {
  final addedIds = {for (final category in added) category.id};
  return [...categories.where((category) => !addedIds.contains(category.id)), ...added];
}

class _SubcategorySheet extends StatelessWidget {
  final models.Category parent;
  final List<models.Category> subcategories;
  final String? selectedCategoryId;
  final WidgetBuilder? titleAction;

  const _SubcategorySheet({
    required this.parent,
    required this.subcategories,
    required this.selectedCategoryId,
    required this.titleAction,
  });

  @override
  Widget build(BuildContext context) {
    return _TileSheet(
      title: parent.name,
      titleAction: titleAction,
      tiles: [
        for (final category in [parent, ...subcategories])
          CategoryTile(
            category: category,
            selected: category.id == selectedCategoryId,
            onTap: () => Navigator.of(context).pop(CategoryChoice(category)),
          ),
      ],
    );
  }
}

/// A large title, [header] and a grid. All of it scrolls, so that it also fits
/// above the keyboard with large text.
class _TileSheet extends StatelessWidget {
  static const _maxHeightShare = 0.75;
  static const _horizontalPadding = 12.0;
  static const _minTileWidth = 96.0;
  static const _phoneColumns = 4;
  static const _phoneColumnsWithLargeText = 3;
  static const _largeTextScale = 1.3;

  final String title;
  final WidgetBuilder? titleAction;
  final List<Widget> header;
  final List<Widget> tiles;

  const _TileSheet({
    required this.title,
    required this.titleAction,
    this.header = const [],
    required this.tiles,
  });

  static int _columnsFor(double width, TextScaler textScaler) {
    final textScale = textScaler.scale(_minTileWidth) / _minTileWidth;
    final minColumns = textScale > _largeTextScale ? _phoneColumnsWithLargeText : _phoneColumns;
    return max(minColumns, width ~/ (_minTileWidth * textScale));
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * _maxHeightShare;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final gridWidth = constraints.maxWidth - 2 * _horizontalPadding;
          final columns = _columnsFor(gridWidth, MediaQuery.textScalerOf(context));
          return CustomScrollView(
            shrinkWrap: true,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                sliver: SliverList.list(
                  children: [
                    SheetTitle(title, action: titleAction?.call(context)),
                    ...header,
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(_horizontalPadding, 0, _horizontalPadding, 16)
                    .aboveSystemBar(context),
                sliver: SliverList.builder(
                  itemCount: (tiles.length / columns).ceil(),
                  itemBuilder: (context, row) => _TileRow(
                    tiles: tiles.skip(row * columns).take(columns).toList(),
                    columns: columns,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Unlike a grid it takes its height from the tiles, which grow with the text.
class _TileRow extends StatelessWidget {
  final List<Widget> tiles;
  final int columns;

  const _TileRow({required this.tiles, required this.columns});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final tile in tiles) Expanded(child: tile),
          if (tiles.length < columns) Spacer(flex: columns - tiles.length),
        ],
      ),
    );
  }
}
