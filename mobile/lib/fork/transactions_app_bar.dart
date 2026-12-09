import 'package:flutter/material.dart';

import 'fork_strings.dart';
import 'sync_status.dart';

class TransactionsAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final bool isSearching;
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onToggleSearch;
  final PreferredSizeWidget monthTabs;
  final bool showMonthTabs;
  final PreferredSizeWidget? filterBar;
  final List<Widget> actions;
  final String? syncStatus;

  const TransactionsAppBar({
    super.key,
    this.title = ForkStrings.transactionsTab,
    required this.isSearching,
    required this.searchController,
    required this.onQueryChanged,
    required this.onToggleSearch,
    required this.monthTabs,
    required this.showMonthTabs,
    this.filterBar,
    this.actions = const [],
    this.syncStatus,
  });

  static const _noBottom = PreferredSize(
    preferredSize: Size.zero,
    child: SizedBox.shrink(),
  );

  // AppBar nests its title differently with and without a bottom, so dropping
  // the bottom would recreate the search field and lose its focus and text.
  PreferredSizeWidget get _bottom {
    if (showMonthTabs) return monthTabs;
    return filterBar ?? _noBottom;
  }

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + _bottom.preferredSize.height);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: isSearching
          ? TextField(
              controller: searchController,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: ForkStrings.searchTransactions,
                border: InputBorder.none,
              ),
              onChanged: onQueryChanged,
            )
          : TitleWithStatus(title: title, status: syncStatus),
      actions: [
        ...actions,
        IconButton(
          tooltip: ForkStrings.searchTransactions,
          icon: Icon(isSearching ? Icons.close : Icons.search),
          onPressed: onToggleSearch,
        ),
      ],
      bottom: _bottom,
    );
  }
}

/// Replaces [TransactionsAppBar] while rows are selected.
class SelectionAppBar extends StatelessWidget implements PreferredSizeWidget {
  final int selectedCount;
  final VoidCallback onCancel;
  final VoidCallback onSetCategory;
  final VoidCallback onSetTags;
  final VoidCallback onDelete;
  final PreferredSizeWidget? bottom;

  const SelectionAppBar({
    super.key,
    required this.selectedCount,
    required this.onCancel,
    required this.onSetCategory,
    required this.onSetTags,
    required this.onDelete,
    this.bottom,
  });

  @override
  Size get preferredSize => Size.fromHeight(
        kToolbarHeight + (bottom?.preferredSize.height ?? 0),
      );

  @override
  Widget build(BuildContext context) {
    return AppBar(
      leading: IconButton(
        tooltip: ForkStrings.cancel,
        icon: const Icon(Icons.close),
        onPressed: onCancel,
      ),
      title: Text(ForkStrings.selectedCount(selectedCount)),
      actions: [
        IconButton(
          tooltip: ForkStrings.setCategory,
          icon: const Icon(Icons.category_outlined),
          onPressed: onSetCategory,
        ),
        IconButton(
          tooltip: ForkStrings.setTags,
          icon: const Icon(Icons.sell_outlined),
          onPressed: onSetTags,
        ),
        IconButton(
          tooltip: ForkStrings.delete,
          icon: const Icon(Icons.delete),
          onPressed: onDelete,
        ),
      ],
      bottom: bottom,
    );
  }
}
