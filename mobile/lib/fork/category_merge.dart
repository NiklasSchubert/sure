import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/category.dart' as models;
import 'category_picker_sheet.dart';
import 'strings/category_management_strings.dart';

/// The categories the server lets [sources] be merged into: subcategories move
/// along, and they can only sit below a top-level category.
List<models.Category> mergeTargetsFor(
  List<models.Category> sources,
  List<models.Category> categories,
) {
  final sourceIds = {for (final source in sources) source.id};
  final needsTopLevelTarget = sources.any((source) => source.subcategoriesCount > 0);

  return categories.where((category) {
    if (sourceIds.contains(category.id)) return false;
    return category.parent == null || !needsTopLevelTarget;
  }).toList();
}

/// Lets the user pick where [sources] go and confirm it. Completes with null
/// when there is no possible target or the user backs out.
Future<models.Category?> chooseMergeTarget(
  BuildContext context, {
  required List<models.Category> sources,
  required List<models.Category> categories,
}) async {
  final targets = mergeTargetsFor(sources, categories);
  if (targets.isEmpty) {
    final noTarget = CategoryManagementStrings.of(context).noTarget;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(noTarget)));
    return null;
  }

  final picked = await showCategoryPicker(
    context,
    categories: targets,
    offersUncategorized: false,
    // It could be a subcategory, which is no target for a category with its own
    offersNew: false,
  );
  final target = picked?.category;
  if (target == null || !context.mounted) return null;

  final confirmed = await _confirmMerge(context, sources, target);
  return confirmed ? target : null;
}

Future<bool> _confirmMerge(
  BuildContext context,
  List<models.Category> sources,
  models.Category target,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final strings = CategoryManagementStrings.of(context);
      return AlertDialog(
        title: Text(strings.mergeQuestion(target.displayName)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(strings.mergeExplanation),
              const SizedBox(height: 8),
              for (final source in sources) Text('• ${source.displayName}'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(strings.merge),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}
