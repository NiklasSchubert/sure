import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import '../widgets/money_text.dart';
import 'strings/transaction_edit_strings.dart';

/// An amount to type, with the switch between expense and income beside it. It
/// takes its colour from the text around it, as in a `TransactionColorBlock`.
class SignedAmountField extends StatelessWidget {
  static const _switchWidth = 2 * _SignSwitch.segmentWidth + SureSpacing.lg;
  static const _minFieldWidth = 170.0;
  static const _padding = SureSpacing.lg;

  // The cursor and the gap before the currency
  static const _reservedWidth = 10.0;
  static const _shrinkSteps = [1.0, 0.9, 0.8, 0.7, 0.6, 0.5, 0.4];

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String currency;
  final bool isIncome;
  final ValueChanged<bool> onIncomeChanged;
  final FormFieldValidator<String>? validator;
  final bool isEnabled;
  final bool isObscured;

  const SignedAmountField({
    super.key,
    required this.controller,
    this.focusNode,
    required this.currency,
    required this.isIncome,
    required this.onIncomeChanged,
    this.validator,
    this.isEnabled = true,
    this.isObscured = false,
  });

  @override
  Widget build(BuildContext context) {
    final minFieldWidth = MediaQuery.textScalerOf(context).scale(_minFieldWidth);
    return LayoutBuilder(
      builder: (context, constraints) {
        final widthBesideSwitch = constraints.maxWidth - _switchWidth;
        final fitsBesideSwitch = widthBesideSwitch >= minFieldWidth;
        return Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: SureSpacing.md,
          children: [
            _SignSwitch(isIncome: isIncome, onChanged: isEnabled ? onIncomeChanged : null),
            _field(
              context,
              width: max(0, fitsBesideSwitch ? widthBesideSwitch : constraints.maxWidth),
            ),
          ],
        );
      },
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

  Widget _field(BuildContext context, {required double width}) {
    final color =
        DefaultTextStyle.of(context).style.color ?? Theme.of(context).colorScheme.onSurface;
    final textTheme = Theme.of(context).textTheme;
    final currencyStyle =
        DefaultTextStyle.of(context).style.merge(textTheme.titleSmall).copyWith(color: color);
    final amountStyle = SureMoney.tabular(textTheme.headlineSmall)
        .copyWith(color: color, fontWeight: FontWeight.bold);

    return SizedBox(
      width: width,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => _input(
          context,
          color: color,
          style: _fitting(context, amountStyle, currencyStyle, width),
          currencyStyle: currencyStyle,
        ),
      ),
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
            fillColor: color.withValues(alpha: 0.08),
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

class _SignSwitch extends StatelessWidget {
  static const segmentWidth = 44.0;
  static const _segmentHeight = 40.0;

  final bool isIncome;
  final ValueChanged<bool>? onChanged;

  const _SignSwitch({required this.isIncome, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final strings = TransactionEditStrings.of(context);
    final color = DefaultTextStyle.of(context).style.color ?? Theme.of(context).colorScheme.onSurface;
    final borderColor = color.withValues(alpha: 0.4);
    final change = onChanged;

    return ToggleButtons(
      isSelected: [!isIncome, isIncome],
      onPressed: change == null ? null : (index) => change(index == 1),
      constraints: const BoxConstraints(minWidth: segmentWidth, minHeight: _segmentHeight),
      borderRadius: BorderRadius.circular(SureSpacing.lg),
      color: color,
      selectedColor: color,
      disabledColor: color.withValues(alpha: 0.6),
      fillColor: color.withValues(alpha: 0.2),
      borderColor: borderColor,
      selectedBorderColor: borderColor,
      disabledBorderColor: borderColor,
      children: [
        Tooltip(message: strings.expense, child: const Icon(Icons.remove)),
        Tooltip(message: strings.income, child: const Icon(Icons.add)),
      ],
    );
  }
}
