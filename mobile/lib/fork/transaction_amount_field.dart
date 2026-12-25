import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import '../widgets/money_text.dart';
import 'strings/transaction_edit_strings.dart';

/// An amount to type, without a sign. It takes its colour from the text around
/// it, as in a `TransactionColorBlock`.
class TransactionAmountField extends StatelessWidget {
  static const _padding = SureSpacing.lg;

  // The cursor and the gap before the currency
  static const _reservedWidth = 10.0;
  static const _shrinkSteps = [1.0, 0.9, 0.8, 0.7, 0.6, 0.5, 0.4, 0.3];

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String currency;
  final FormFieldValidator<String>? validator;
  final bool isEnabled;
  final bool isObscured;

  const TransactionAmountField({
    super.key,
    required this.controller,
    this.focusNode,
    required this.currency,
    this.validator,
    this.isEnabled = true,
    this.isObscured = false,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        DefaultTextStyle.of(context).style.color ?? Theme.of(context).colorScheme.onSurface;
    final textTheme = Theme.of(context).textTheme;
    final currencyStyle =
        DefaultTextStyle.of(context).style.merge(textTheme.titleSmall).copyWith(color: color);
    final amountStyle = SureMoney.tabular(textTheme.headlineLarge)
        .copyWith(color: color, fontWeight: FontWeight.bold);

    return LayoutBuilder(
      builder: (context, constraints) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) => _input(
          context,
          color: color,
          style: _fitting(context, amountStyle, currencyStyle, constraints.maxWidth),
          currencyStyle: currencyStyle,
        ),
      ),
    );
  }

  /// [style] in the largest size that shows the whole amount.
  TextStyle _fitting(
    BuildContext context,
    TextStyle style,
    TextStyle currencyStyle,
    double width,
  ) {
    double widthOf(String text, TextStyle textStyle) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: textStyle),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final measured = painter.width;
      painter.dispose();
      return measured;
    }

    final available = width - 2 * _padding - _reservedWidth - widthOf(currency, currencyStyle);
    final fontSize = style.fontSize ?? 24;
    final sizes = [for (final step in _shrinkSteps) style.copyWith(fontSize: fontSize * step)];
    return sizes.firstWhere(
      (sized) => widthOf(controller.text, sized) <= available,
      orElse: () => sizes.last,
    );
  }

  Widget _input(
    BuildContext context, {
    required Color color,
    required TextStyle style,
    required TextStyle currencyStyle,
  }) {
    OutlineInputBorder border([double width = 0]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(SureSpacing.lg),
          borderSide: width == 0 ? BorderSide.none : BorderSide(color: color, width: width),
        );

    return MergeSemantics(
      child: Semantics(
        label: TransactionEditStrings.of(context).amount,
        child: TextFormField(
          controller: controller,
          focusNode: focusNode,
          enabled: isEnabled,
          obscureText: isObscured,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autovalidateMode: AutovalidateMode.onUserInteraction,
          validator: validator,
          textAlign: TextAlign.end,
          cursorColor: color,
          style: style,
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.all(_padding),
            filled: false,
            hintText: '0',
            hintStyle: TextStyle(color: color.withValues(alpha: 0.6)),
            suffixText: currency,
            suffixStyle: currencyStyle,
            // Red would not be readable on every colour
            errorStyle: TextStyle(color: color, fontWeight: FontWeight.bold),
            border: border(),
            enabledBorder: border(),
            disabledBorder: border(),
            focusedBorder: border(1.5),
            errorBorder: border(1.5),
            focusedErrorBorder: border(2),
          ),
        ),
      ),
    );
  }
}
