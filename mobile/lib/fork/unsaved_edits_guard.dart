import 'package:flutter/material.dart';

import 'strings/transaction_edit_strings.dart';

/// Tells the user when edits on the page stand in the way of an action.
bool isBlockedByUnsavedEdits(BuildContext context, bool Function()? hasUnsavedEdits) {
  final isBlocked = hasUnsavedEdits?.call() ?? false;
  if (isBlocked) {
    final reason = TransactionEditStrings.of(context).unsavedEdits;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reason)));
  }
  return isBlocked;
}

/// Asks before what the user entered is lost.
Future<bool> confirmDiscard(BuildContext context) async {
  final strings = TransactionEditStrings.of(context);
  final discards = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(strings.discardQuestion),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(strings.keepEditing),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          child: Text(strings.discard),
        ),
      ],
    ),
  );
  return discards == true;
}

/// Asks before its page or sheet closes with unsaved edits. A bottom sheet has
/// to be opened with `showFormSheet`, as the stock one closes unasked when
/// dragged. [Navigator.pop] closes without asking.
class UnsavedEditsGuard extends StatelessWidget {
  /// What the user types into, where that does not rebuild this widget.
  final List<Listenable> entries;
  final bool Function() hasUnsavedEdits;

  /// Whether to stay open, without a question, until a save is through.
  final bool staysOpen;
  final Widget child;

  const UnsavedEditsGuard({
    super.key,
    this.entries = const [],
    required this.hasUnsavedEdits,
    this.staysOpen = false,
    required this.child,
  });

  Future<void> _leave(BuildContext context, Object? result) async {
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    final discards = await confirmDiscard(context);
    if (discards && (route?.isCurrent ?? false)) navigator.pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(entries),
      child: child,
      builder: (context, child) => PopScope<Object?>(
        canPop: !staysOpen && !hasUnsavedEdits(),
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && !staysOpen) _leave(context, result);
        },
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}
