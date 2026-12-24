import 'package:flutter/material.dart';

import '../models/category.dart' as models;
import '../theme/sure_spacing.dart';
import 'category_avatar.dart';
import 'strings/transaction_edit_strings.dart';

const _colorChange = Duration(milliseconds: 300);

/// The head of a transaction in the colour of its category, with the icon on
/// one side and the amount above the category's name on the other. What it
/// contains finds a readable colour in its [DefaultTextStyle] and [IconTheme].
class TransactionColorBlock extends StatelessWidget {
  static const _iconSize = 64.0;

  final models.Category? category;
  final String categoryName;

  /// Stands in for the icon of [category].
  final Widget? avatar;

  /// Null while the category cannot be changed.
  final VoidCallback? onPickCategory;
  final Widget amount;

  const TransactionColorBlock({
    super.key,
    required this.category,
    required this.categoryName,
    this.avatar,
    required this.onPickCategory,
    required this.amount,
  });

  @override
  Widget build(BuildContext context) {
    final colors = _blockColors(Theme.of(context).colorScheme, category);
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : _colorChange;

    return AnimatedContainer(
      duration: duration,
      curve: Curves.easeInOut,
      color: colors.fill,
      padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl, vertical: SureSpacing.lg),
      child: Material(
        type: MaterialType.transparency,
        child: IconTheme.merge(
          data: IconThemeData(color: colors.text),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: colors.text),
            child: Row(
              spacing: SureSpacing.lg,
              children: [
                _icon(duration),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [amount, _name(context, colors.text)],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _icon(Duration duration) {
    // The name beside it does the same for a screen reader
    return ExcludeSemantics(
      child: InkWell(
        onTap: onPickCategory,
        borderRadius: BorderRadius.circular(_iconSize / 4),
        child: AnimatedSwitcher(
          duration: duration,
          child: KeyedSubtree(
            key: ValueKey(category?.id),
            child: avatar ?? CategoryAvatar(category: category, size: _iconSize),
          ),
        ),
      ),
    );
  }

  Widget _name(BuildContext context, Color color) {
    final isChangeable = onPickCategory != null;
    return Semantics(
      button: isChangeable,
      hint: isChangeable ? TransactionEditStrings.of(context).changeCategory : null,
      child: InkWell(
        onTap: onPickCategory,
        borderRadius: BorderRadius.circular(SureSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  categoryName,
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(color: color),
                ),
              ),
              if (isChangeable) const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }
}

({Color fill, Color text}) _blockColors(ColorScheme scheme, models.Category? category) {
  // Where black and white text are equally readable
  const evenLuminance = 0.179;

  final base = parseHexColor(category?.color) ?? scheme.primary;
  final isDark = scheme.brightness == Brightness.dark;
  final veil =
      isDark ? Colors.black.withValues(alpha: 0.35) : Colors.white.withValues(alpha: 0.55);
  final fill = Color.alphaBlend(veil, base);
  final isLightFill = fill.computeLuminance() > evenLuminance;
  return (fill: fill, text: isLightFill ? Colors.black : Colors.white);
}
