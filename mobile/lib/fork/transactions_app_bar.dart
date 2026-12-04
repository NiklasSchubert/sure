import 'package:flutter/material.dart';

import 'fork_strings.dart';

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
  final String? bankSyncStatus;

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
    this.bankSyncStatus,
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

  Widget _title(BuildContext context) {
    final titleText = Text(title);
    final status = bankSyncStatus;
    if (status == null) return titleText;

    final theme = Theme.of(context);
    final statusStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [titleText, Text(status, style: statusStyle)],
    );
  }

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
          : _title(context),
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
  final VoidCallback onDelete;
  final PreferredSizeWidget? bottom;

  const SelectionAppBar({
    super.key,
    required this.selectedCount,
    required this.onCancel,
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
          tooltip: ForkStrings.delete,
          icon: const Icon(Icons.delete),
          onPressed: onDelete,
        ),
      ],
      bottom: bottom,
    );
  }
}
