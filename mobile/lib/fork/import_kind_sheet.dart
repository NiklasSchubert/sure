import 'package:flutter/material.dart';

import 'import_setup.dart';
import 'list_page_parts.dart';
import 'sheet_body.dart';
import 'strings/automatic_import_strings.dart';

/// [allowed] are those the user may import from the app. Servers that cannot ask
/// about a file only take one that needs no questions.
typedef ImportKinds = ({Set<ImportKind> allowed, bool canSetUp});

/// [kind] is null for one that needs the browser.
typedef ImportKindChoice = ({ImportKind? kind});

/// Null when dismissed.
Future<ImportKindChoice?> chooseImportKind(BuildContext context, ImportKinds kinds) {
  return showModalBottomSheet<ImportKindChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final strings = AutomaticImportStrings.of(sheetContext);
      final refusal = kinds.canSetUp ? strings.notForGuests : strings.kindUnsupported;
      void choose(ImportKind? kind) =>
          Navigator.pop<ImportKindChoice>(sheetContext, (kind: kind));

      final rows = [
        for (final kind in ImportKind.values)
          ListTile(
            title: Text(strings.kindName(kind.type)),
            subtitle: kinds.allowed.contains(kind) ? null : Text(refusal),
            enabled: kinds.allowed.contains(kind),
            onTap: () => choose(kind),
          ),
        ListTile(
          title: Text(strings.otherKinds),
          subtitle: Text(strings.otherKindsHint),
          trailing: const Icon(Icons.open_in_browser),
          onTap: () => choose(null),
        ),
      ];
      return SheetBody(
        title: strings.kindQuestion,
        slivers: [SheetRows(count: rows.length, rowBuilder: (_, index) => rows[index])],
      );
    },
  );
}
