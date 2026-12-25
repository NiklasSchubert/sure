import 'package:flutter/material.dart';

import '../models/category.dart' as models;
import '../theme/sure_spacing.dart';
import 'app_look.dart';
import 'category_avatar.dart';
import 'category_colors.dart';
import 'strings/transaction_edit_strings.dart';

/// How long the block and its tabs take to change their colours.
Duration blockColorChange(BuildContext context) => MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 300);

/// The head of a transaction in the colour of its category, with the icon on
/// one side and the amount above the category's name on the other. What it
/// contains finds a readable colour in its [DefaultTextStyle] and [IconTheme].
///
/// While the amount can be edited, the icon opens the categories and the side
/// beside it edits the amount. Otherwise all of the block opens the categories.
class TransactionColorBlock extends StatelessWidget {
  static const _iconSize = 64.0;

  final models.Category? category;
  final String categoryName;

  /// Stands in for the icon of [category].
  final String? iconName;

  /// Null while the category cannot be changed.
  final VoidCallback? onPickCategory;

  /// Null while the amount cannot be edited.
  final VoidCallback? onEditAmount;

  /// Across the full width at the top, as `TransactionTypeTabs`.
  final Widget? tabs;
  final Widget amount;

  const TransactionColorBlock({
    super.key,
    required this.category,
    required this.categoryName,
    this.iconName,
    required this.onPickCategory,
    required this.onEditAmount,
    this.tabs,
    required this.amount,
  });

  @override
  Widget build(BuildContext context) {
    final colors = TransactionBlockColors.of(context, category);
    final tabs = this.tabs;

    return AnimatedContainer(
      duration: blockColorChange(context),
      curve: Curves.easeInOut,
      color: colors.fill,
      child: Material(
        type: MaterialType.transparency,
        child: IconTheme.merge(
          data: IconThemeData(color: colors.text),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: colors.text),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [if (tabs != null) tabs, _head(context, colors)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _head(BuildContext context, TransactionBlockColors colors) {
    final isAmountEditable = onEditAmount != null;
    final opensCategoriesEverywhere = !isAmountEditable && onPickCategory != null;

    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.all(SureSpacing.md),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.all(SureSpacing.md),
                child: _icon(context, colors, hasOwnRipple: isAmountEditable),
              ),
              Expanded(child: _amountAndName(context, colors)),
            ],
          ),
        ),
        if (opensCategoriesEverywhere)
          Positioned.fill(child: _RippleLayer(colors: colors, onTap: onPickCategory)),
      ],
    );
  }

  Widget _icon(BuildContext context, TransactionBlockColors colors, {required bool hasOwnRipple}) {
    final isChangeable = onPickCategory != null;
    final borderRadius = CategoryIconTile.borderRadiusFor(_iconSize);

    return Semantics(
      container: isChangeable,
      button: isChangeable,
      label: isChangeable ? TransactionEditStrings.of(context).changeCategory : null,
      value: isChangeable ? categoryName : null,
      onTap: onPickCategory,
      child: ExcludeSemantics(
        child: Stack(
          children: [
            AnimatedSwitcher(
              duration: blockColorChange(context),
              child: CategoryIconTile(
                key: ValueKey(category?.id),
                iconName: iconName ?? category?.icon,
                color: colors.tile,
                size: _iconSize,
              ),
            ),
            Positioned.fill(
              child: _RippleLayer(
                colors: colors,
                borderRadius: borderRadius,
                onTap: hasOwnRipple ? onPickCategory : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _amountAndName(BuildContext context, TransactionBlockColors colors) {
    final amountAndName = _amountAboveName(context, colors);
    if (onEditAmount == null) return amountAndName;

    return MergeSemantics(
      child: Semantics(
        button: true,
        label: TransactionEditStrings.of(context).changeAmount,
        child: InkWell(
          onTap: onEditAmount,
          borderRadius: AppRadii.controlBorder,
          splashColor: colors.splash,
          highlightColor: colors.highlight,
          focusColor: colors.splash,
          child: amountAndName,
        ),
      ),
    );
  }

  Widget _amountAboveName(BuildContext context, TransactionBlockColors colors) {
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: SureSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            amount,
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SureSpacing.lg,
                vertical: SureSpacing.xs,
              ),
              child: Text(
                categoryName,
                textAlign: TextAlign.end,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(color: colors.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lies on top of what it makes tappable, as an opaque tile would hide a ripple
/// below it.
class _RippleLayer extends StatelessWidget {
  final TransactionBlockColors colors;
  final BorderRadius? borderRadius;
  final VoidCallback? onTap;

  const _RippleLayer({required this.colors, this.borderRadius, required this.onTap});

  @override
  Widget build(BuildContext context) {
    // The icon is the button for a screen reader
    return ExcludeSemantics(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          splashColor: colors.splash,
          highlightColor: colors.highlight,
          focusColor: colors.splash,
        ),
      ),
    );
  }
}

/// The colours of a [TransactionColorBlock] and of the tabs on top of it.
@immutable
class TransactionBlockColors {
  static const _tileShade = 0.25;
  static const _otherTabShade = 0.2;
  static const _visibleContrast = 1.15;
  static const _mutedTextShares = [0.7, 0.8, 0.9];

  final Color fill;
  final Color text;

  /// For a `CategoryIconTile`, which then stands out from [fill].
  final Color tile;
  final Color otherTab;
  final Color otherTabText;

  const TransactionBlockColors._({
    required this.fill,
    required this.text,
    required this.tile,
    required this.otherTab,
    required this.otherTabText,
  });

  factory TransactionBlockColors.of(BuildContext context, models.Category? category) {
    final scheme = Theme.of(context).colorScheme;
    final base = parseHexColor(category?.color) ?? scheme.primary;
    final fill = categoryPastel(base, scheme.brightness);
    final text = textColorOn(fill);
    final otherTab = _otherTabBeside(fill);
    return TransactionBlockColors._(
      fill: fill,
      text: text,
      tile: Color.lerp(base, textColorOn(base), _tileShade) ?? base,
      otherTab: otherTab,
      otherTabText: _mutedTextOn(otherTab),
    );
  }

  Color get splash => text.withValues(alpha: 0.12);
  Color get highlight => text.withValues(alpha: 0.06);

  /// Darker than [fill], or lighter where [fill] is almost black already.
  static Color _otherTabBeside(Color fill) {
    Color shadedWith(Color shade) =>
        Color.alphaBlend(shade.withValues(alpha: _otherTabShade), fill);

    final darker = shadedWith(Colors.black);
    final isVisiblyDarker = contrastRatio(darker, fill) >= _visibleContrast;
    return isVisiblyDarker ? darker : shadedWith(Colors.white);
  }

  static Color _mutedTextOn(Color fill) {
    final text = textColorOn(fill);
    return _mutedTextShares
        .map((share) => Color.lerp(fill, text, share) ?? text)
        .firstWhere((muted) => isReadableOn(fill, muted), orElse: () => text);
  }
}
