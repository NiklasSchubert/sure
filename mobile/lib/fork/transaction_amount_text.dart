import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import '../widgets/money_text.dart';

/// The amount in a `TransactionColorBlock`, in the colour of the text around it.
class TransactionAmountText extends StatelessWidget {
  static const _placeholderOpacity = 0.6;

  final String text;
  final String? semanticsLabel;

  /// Whether [text] only stands in for an amount to enter.
  final bool isPlaceholder;

  const TransactionAmountText(
    this.text, {
    super.key,
    this.semanticsLabel,
    this.isPlaceholder = false,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = DefaultTextStyle.of(context).style.color;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SureSpacing.lg),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          semanticsLabel: semanticsLabel,
          style: SureMoney.tabular(textTheme.headlineLarge).copyWith(
            color: isPlaceholder ? color?.withValues(alpha: _placeholderOpacity) : color,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
