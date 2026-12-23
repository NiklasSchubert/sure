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
