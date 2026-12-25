import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/category.dart' as models;
import '../providers/categories_provider.dart';
import 'category_field.dart';
import 'category_picker_sheet.dart';
import 'category_source.dart';
import 'strings/category_strings.dart';

/// The category of one part of a split, which opens the category sheet.
class SplitCategoryField extends StatefulWidget {
  final String? categoryId;

  /// Gets null for "Uncategorized". Null itself while nothing can be picked.
  final ValueChanged<String?>? onPicked;

  const SplitCategoryField({super.key, required this.categoryId, required this.onPicked});

  @override
  State<SplitCategoryField> createState() => _SplitCategoryFieldState();
}

class _SplitCategoryFieldState extends State<SplitCategoryField> {
  // Has a category created in the sheet before the provider does
  List<models.Category> _seen = const [];

  Future<void> _pick() async {
    final choice = await showCategoryPicker(
      context,
      categories: knownCategories(context.read<CategoriesProvider>(), seen: _seen),
      selectedCategoryId: widget.categoryId,
    );
    if (choice == null || !mounted) return;
    _seen = choice.categories;
    widget.onPicked?.call(choice.categoryId);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final selected = knownCategories(context.watch<CategoriesProvider>(), seen: _seen)
        .where((category) => category.id == widget.categoryId)
        .firstOrNull;
    final hasUnknown = widget.categoryId != null && selected == null;

    return CategoryField(
      label: l.splitEditorCategoryLabel,
      category: selected,
      noneLabel: CategoryStrings.of(context).uncategorized,
      unknownName: hasUnknown ? l.transactionEditCurrentCategory : null,
      onTap: widget.onPicked == null ? null : _pick,
    );
  }
}
