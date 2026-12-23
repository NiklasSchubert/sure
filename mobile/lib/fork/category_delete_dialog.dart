import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/category.dart' as models;
import 'category_avatar.dart';
import 'category_picker_sheet.dart';
import 'strings/category_management_strings.dart';

/// Asks whether to delete [category] and which of [categories] takes over its
/// transactions. Completes with null when cancelled; a choice without a
/// category leaves them uncategorized.
Future<CategoryChoice?> confirmCategoryDeletion(
  BuildContext context, {
  required models.Category category,
  required List<models.Category> categories,
  required Future<int?> transactionCount,
}) {
  return showDialog<CategoryChoice>(
    context: context,
    builder: (_) => _CategoryDeleteDialog(
      category: category,
      replacements: categories.where((c) => c.id != category.id).toList(),
      transactionCount: transactionCount,
    ),
  );
}

class _CategoryDeleteDialog extends StatefulWidget {
  final models.Category category;
  final List<models.Category> replacements;
  final Future<int?> transactionCount;

  const _CategoryDeleteDialog({
    required this.category,
    required this.replacements,
    required this.transactionCount,
  });

  @override
  State<_CategoryDeleteDialog> createState() => _CategoryDeleteDialogState();
}

class _CategoryDeleteDialogState extends State<_CategoryDeleteDialog> {
  CategoryChoice _choice = const CategoryChoice(null);

  Future<void> _pickReplacement() async {
    final picked = await showCategoryPicker(
      context,
      categories: widget.replacements,
      selectedCategoryId: _choice.categoryId,
    );
    if (picked == null || !mounted) return;
    setState(() => _choice = picked);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final strings = CategoryManagementStrings.of(context);
    final replacement = _choice.category;

    return AlertDialog(
      title: Text(strings.deleteQuestion(widget.category.name)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FutureBuilder<int?>(
              future: widget.transactionCount,
              builder: (_, snapshot) {
                final count = snapshot.data;
                if (count == null) return const SizedBox.shrink();
                return Text(strings.affectedTransactions(count));
              },
            ),
            Text(strings.deletedWithCategory),
            if (widget.category.subcategoriesCount > 0) Text(strings.subcategoriesMoveUp),
            const SizedBox(height: 16),
            Text(strings.moveTransactionsTo, style: Theme.of(context).textTheme.labelMedium),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CategoryAvatar(category: replacement, size: 36),
              title: Text(replacement?.displayName ?? strings.uncategorized),
              trailing: const Icon(Icons.arrow_drop_down),
              onTap: _pickReplacement,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_choice),
          style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          child: Text(l.commonDelete),
        ),
      ],
    );
  }
}
