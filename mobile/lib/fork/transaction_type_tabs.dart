import 'package:flutter/material.dart';

import '../models/category.dart' as models;
import '../theme/sure_spacing.dart';
import 'strings/transaction_edit_strings.dart';
import 'transaction_color_block.dart';

/// Switches between expense and income. The selected tab has the colour of the
/// [TransactionColorBlock] of [category], to sit on top of it.
class TransactionTypeTabs extends StatelessWidget {
  final models.Category? category;
  final bool isIncome;

  /// Null while the type cannot be changed.
  final ValueChanged<bool>? onIncomeChanged;

  const TransactionTypeTabs({
    super.key,
    required this.category,
    required this.isIncome,
    required this.onIncomeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final strings = TransactionEditStrings.of(context);
    final colors = TransactionBlockColors.of(context, category);
    final change = onIncomeChanged;

    return Row(
      children: [
        for (final (label, isIncomeTab) in [(strings.expense, false), (strings.income, true)])
          Expanded(
            child: _TypeTab(
              label: label,
              colors: colors,
              isSelected: isIncomeTab == isIncome,
              onTap: change == null ? null : () => change(isIncomeTab),
            ),
          ),
      ],
    );
  }
}

class _TypeTab extends StatelessWidget {
  final String label;
  final TransactionBlockColors colors;
  final bool isSelected;
  final VoidCallback? onTap;

  const _TypeTab({
    required this.label,
    required this.colors,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final duration = blockColorChange(context);
    final textColor = isSelected ? colors.text : colors.otherTabText;

    return AnimatedContainer(
      duration: duration,
      curve: Curves.easeInOut,
      color: isSelected ? colors.fill : colors.otherTab,
      child: Material(
        type: MaterialType.transparency,
        // Android reads the label out when a tab becomes the selected one
        child: Semantics(
          container: true,
          button: true,
          enabled: onTap != null,
          selected: isSelected,
          inMutuallyExclusiveGroup: true,
          child: InkWell(
            onTap: onTap,
            splashColor: colors.splash,
            highlightColor: colors.highlight,
            child: Container(
              constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
              alignment: Alignment.center,
              padding: const EdgeInsets.all(SureSpacing.md),
              child: AnimatedDefaultTextStyle(
                duration: duration,
                style: (Theme.of(context).textTheme.titleSmall ?? const TextStyle()).copyWith(
                  color: textColor,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
