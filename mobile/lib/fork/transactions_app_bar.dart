import 'package:flutter/material.dart';

import 'fork_strings.dart';

class TransactionsAppBar extends StatelessWidget implements PreferredSizeWidget {
  final bool isSearching;
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onToggleSearch;
  final PreferredSizeWidget monthTabs;
  final bool showMonthTabs;
  final PreferredSizeWidget? filterBar;
  final List<Widget> actions;

  const TransactionsAppBar({
    super.key,
    required this.isSearching,
    required this.searchController,
    required this.onQueryChanged,
    required this.onToggleSearch,
    required this.monthTabs,
    required this.showMonthTabs,
    this.filterBar,
    this.actions = const [],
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
          : const Text(ForkStrings.transactionsTab),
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
