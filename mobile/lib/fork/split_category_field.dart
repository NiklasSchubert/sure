import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/category.dart' as models;
import '../providers/categories_provider.dart';
import '../theme/sure_spacing.dart';
import 'category_avatar.dart';
import 'category_picker_sheet.dart';
import 'category_source.dart';
import 'recurring_form_fields.dart';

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
  static const _tileSize = 32.0;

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
    final unnamed =
        widget.categoryId == null ? l.splitUncategorized : l.transactionEditCurrentCategory;

    return RecurringTapField(
      label: l.splitEditorCategoryLabel,
      text: selected?.displayName ?? unnamed,
      onTap: widget.onPicked == null ? null : _pick,
      trailing: Padding(
        padding: const EdgeInsetsDirectional.only(end: SureSpacing.lg),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: SureSpacing.sm,
          children: [
            CategoryAvatar(category: selected, size: _tileSize),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
  }
}
