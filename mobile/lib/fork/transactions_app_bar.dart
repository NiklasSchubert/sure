import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'strings/bulk_edit_strings.dart';
import 'strings/transaction_strings.dart';
import 'sync_status.dart';

class TransactionsAppBar extends StatelessWidget implements PreferredSizeWidget {
  /// Null for the tab that lists every account's transactions.
  final String? title;
  final bool isSearching;
  final TextEditingController searchController;

  /// The field never takes the focus itself: whoever opens the search asks for it.
  final FocusNode searchFocus;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onToggleSearch;
  final PreferredSizeWidget monthTabs;
  final bool showMonthTabs;
  final PreferredSizeWidget? filterBar;
  final List<Widget> actions;
  final String? syncStatus;

  const TransactionsAppBar({
    super.key,
    this.title,
    required this.isSearching,
    required this.searchController,
    required this.searchFocus,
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
    final strings = TransactionStrings.of(context);
    return AppBar(
      title: isSearching
          ? _SearchField(
              controller: searchController,
              focusNode: searchFocus,
              onQueryChanged: onQueryChanged,
            )
          : TitleWithStatus(title: title ?? strings.transactionsTab, status: syncStatus),
      actions: [
        ...actions,
        IconButton(
          tooltip: strings.searchTransactions,
          icon: Icon(isSearching ? Icons.close : Icons.search),
          onPressed: onToggleSearch,
        ),
      ],
      bottom: _bottom,
    );
  }
}

class _SearchField extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onQueryChanged;

  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onQueryChanged,
  });

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> with WidgetsBindingObserver {
  bool _isKeyboardOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Closing the keyboard leaves the focus in the field, which opens it again
  // whenever the app comes back to the page
  @override
  void didChangeMetrics() {
    final wasKeyboardOpen = _isKeyboardOpen;
    _isKeyboardOpen = View.of(context).viewInsets.bottom > 0;
    if (wasKeyboardOpen && !_isKeyboardOpen) widget.focusNode.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      decoration: InputDecoration(
        hintText: TransactionStrings.of(context).searchTransactions,
        border: InputBorder.none,
      ),
      onChanged: widget.onQueryChanged,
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
    final l = AppLocalizations.of(context);
    final strings = BulkEditStrings.of(context);
    return AppBar(
      leading: IconButton(
        tooltip: l.commonCancel,
        icon: const Icon(Icons.close),
        onPressed: onCancel,
      ),
      title: Text(strings.selectedCount(selectedCount)),
      actions: [
        IconButton(
          tooltip: strings.setCategory,
          icon: const Icon(Icons.category_outlined),
          onPressed: onSetCategory,
        ),
        IconButton(
          tooltip: strings.setTags,
          icon: const Icon(Icons.sell_outlined),
          onPressed: onSetTags,
        ),
        IconButton(
          tooltip: l.commonDelete,
          icon: const Icon(Icons.delete),
          onPressed: onDelete,
        ),
      ],
      bottom: bottom,
    );
  }
}
