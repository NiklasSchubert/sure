import 'package:flutter/material.dart';

import '../models/category.dart' as models;
import 'category_avatar.dart';
import 'recurring_form_fields.dart';
import 'strings/category_strings.dart';

/// Shows a category the way its tile in the category sheet does, and opens the sheet.
class CategoryField extends StatelessWidget {
  static const _avatarSize = 36.0;

  final String label;

  /// Null for the choice of none, while nothing was chosen, or with an [unknownName].
  final models.Category? category;

  /// What it means to choose no category. Without it one has to be chosen, and the
  /// field asks for it.
  final String? noneLabel;

  /// Stands in for a category that was chosen but is not known.
  final String? unknownName;

  /// Null while the choice cannot be changed.
  final VoidCallback? onTap;
  final String? error;

  const CategoryField({
    super.key,
    required this.label,
    required this.category,
    this.noneLabel,
    this.unknownName,
    required this.onTap,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    final isNoneChosen = category == null && unknownName == null && noneLabel != null;
    final hasTile = category != null || isNoneChosen;
    return RecurringTapField(
      label: label,
      text: category?.displayName ??
          unknownName ??
          noneLabel ??
          CategoryStrings.of(context).chooseCategory,
      leading: hasTile ? CategoryAvatar(category: category, size: _avatarSize) : null,
      icon: Icons.arrow_drop_down,
      onTap: onTap,
      error: error,
    );
  }
}
