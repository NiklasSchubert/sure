import 'package:flutter/material.dart';

import '../models/category.dart' as models;
import 'category_avatar.dart';
import 'strings/category_management_strings.dart';
import 'strings/category_strings.dart';

const categoryTileAvatarSize = 64.0;

/// A category as a square icon with its name below. A null [category] stands
/// for "Uncategorized".
class CategoryTile extends StatelessWidget {
  static const _borderWidth = 3.0;

  final models.Category? category;
  final bool selected;

  /// For where subcategories are not listed below their parent.
  final bool showsParent;
  final double avatarSize;
  final VoidCallback onTap;

  const CategoryTile({
    super.key,
    required this.category,
    required this.selected,
    required this.onTap,
    this.showsParent = false,
    this.avatarSize = categoryTileAvatarSize,
  });

  /// Of a tile that does not show its parent, for lists that need it up front.
  static double heightFor(BuildContext context, {double avatarSize = categoryTileAvatarSize}) {
    final style = Theme.of(context).textTheme.labelMedium;
    final label = TextPainter(
      text: TextSpan(text: ' ', style: style),
      strutStyle: _fixedLineHeight(style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final labelHeight = label.height;
    label.dispose();
    return avatarSize + _LabelledTile.labelGap + labelHeight + _LabelledTile.padding.vertical;
  }

  @override
  Widget build(BuildContext context) {
    final uncategorized = CategoryStrings.of(context).uncategorized;
    final borderColor = selected ? _borderColor(context) : Colors.transparent;

    return _LabelledTile(
      label: category?.name ?? uncategorized,
      caption: showsParent ? category?.parent?.name : null,
      fullName: category?.displayName ?? uncategorized,
      selected: selected,
      onTap: onTap,
      picture: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: _avatarRadius(avatarSize),
          border: Border.all(color: borderColor, width: _borderWidth),
        ),
        child: CategoryAvatar(category: category, size: avatarSize),
      ),
    );
  }

  Color _borderColor(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final categoryColor = parseHexColor(category?.color);
    if (categoryColor == null) return colorScheme.onSurfaceVariant;
    return Color.lerp(categoryColor, colorScheme.onSurface, 0.35) ?? categoryColor;
  }
}

/// Ends a grid of [CategoryTile]s.
class NewCategoryTile extends StatelessWidget {
  final VoidCallback onTap;

  const NewCategoryTile({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return _LabelledTile(
      label: CategoryStrings.of(context).newTile,
      fullName: CategoryManagementStrings.of(context).newCategory,
      selected: false,
      onTap: onTap,
      picture: Container(
        width: categoryTileAvatarSize,
        height: categoryTileAvatarSize,
        decoration: BoxDecoration(
          borderRadius: _avatarRadius(categoryTileAvatarSize),
          border: Border.all(color: colorScheme.outline, width: 1.5),
        ),
        child: Icon(Icons.add, size: 28, color: colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// That of a [CategoryAvatar], which is 18 at a size of 68.
BorderRadius _avatarRadius(double avatarSize) => BorderRadius.circular(avatarSize * 18 / 68);

/// Keeps emojis in a name from making its line higher than the others.
StrutStyle? _fixedLineHeight(TextStyle? style) =>
    style == null ? null : StrutStyle.fromTextStyle(style, forceStrutHeight: true);

class _LabelledTile extends StatelessWidget {
  static const padding = EdgeInsets.symmetric(vertical: 4, horizontal: 2);
  static const labelGap = 4.0;

  final Widget picture;
  final String label;
  final String? caption;

  /// Read out, and shown on a long press because [label] may be cut off.
  final String fullName;
  final bool selected;
  final VoidCallback onTap;

  const _LabelledTile({
    required this.picture,
    required this.label,
    this.caption,
    required this.fullName,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caption = this.caption;

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: fullName,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: fullName,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                picture,
                const SizedBox(height: labelGap),
                _OneLine(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : null,
                  ),
                ),
                if (caption != null)
                  _OneLine(
                    caption,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OneLine extends StatelessWidget {
  final String text;
  final TextStyle? style;

  const _OneLine(this.text, {required this.style});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.fade,
      textAlign: TextAlign.center,
      strutStyle: _fixedLineHeight(style),
      style: style,
    );
  }
}
