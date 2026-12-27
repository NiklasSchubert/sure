import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

/// Asks before everything on a page is deleted. [consequences] say how much that
/// is and what becomes of the transactions.
Future<bool> confirmDeletionOfAll(
  BuildContext context, {
  required String question,
  required List<String> consequences,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final l = AppLocalizations.of(context);
      return AlertDialog(
        title: Text(question),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [for (final consequence in consequences) Text(consequence)],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: Text(l.commonDelete),
          ),
        ],
      );
    },
  );
  return confirmed ?? false;
}
