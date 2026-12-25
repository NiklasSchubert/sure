import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/sure_spacing.dart';
import '../widgets/money_text.dart';
import 'app_look.dart';
import 'busy.dart';
import 'calculator_input.dart';
import 'decimal_text.dart';
import 'form_sheet.dart';
import 'sheet_title.dart';
import 'strings/calculator_strings.dart';

/// Asks for an amount in [currency] with a number pad. Completes with a plain
/// decimal, or with null when it is dismissed. [needsPositive] refuses zero.
/// [onInputChanged] lets the caller keep what was typed until then.
Future<String?> showAmountCalculator(
  BuildContext context, {
  required CalculatorInput initialInput,
  required String currency,
  bool needsPositive = false,
  ValueChanged<CalculatorInput>? onInputChanged,
}) {
  return showFormSheet<String>(
    context,
    useSafeArea: true,
    builder: (context) {
      final strings = CalculatorStrings.of(context);
      return AmountCalculator(
        initialInput: initialInput,
        currency: currency,
        needsPositive: needsPositive,
        confirmLabel: strings.setAmount,
        onInputChanged: onInputChanged,
        onConfirmed: (amount) {
          final isOpen = ModalRoute.of(context)?.isCurrent ?? false;
          if (isOpen) Navigator.of(context).pop(amount);
        },
        displayBuilder: (context, display) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetTitle(strings.amount),
              display,
            ],
          ),
        ),
      );
    },
  );
}

/// The content of a sheet that calculates an amount: a display, a number pad and
/// a button. Beside each other on a phone on its side.
class AmountCalculator extends StatefulWidget {
  final CalculatorInput initialInput;
  final String currency;
  final bool needsPositive;
  final String confirmLabel;
  final bool isBusy;

  /// Why the last confirmed amount was not taken.
  final String? failure;
  final ValueChanged<CalculatorInput>? onInputChanged;

  /// Gets a plain decimal with no more decimals than [currency] can store.
  final ValueChanged<String> onConfirmed;

  /// Puts the display into its surroundings. It takes its colour from the text
  /// around it.
  final Widget Function(BuildContext context, Widget display) displayBuilder;

  const AmountCalculator({
    super.key,
    required this.initialInput,
    required this.currency,
    required this.needsPositive,
    required this.confirmLabel,
    this.isBusy = false,
    this.failure,
    this.onInputChanged,
    required this.onConfirmed,
    required this.displayBuilder,
  });

  @override
  State<AmountCalculator> createState() => _AmountCalculatorState();
}

class _AmountCalculatorState extends State<AmountCalculator> {
  static const _lowScreen = 600.0;

  final _displayKey = GlobalKey();
  final _displayScroll = ScrollController();
  late CalculatorInput _input = widget.initialInput;

  @override
  void initState() {
    super.initState();
    _keepDisplayInView();
  }

  @override
  void dispose() {
    _displayScroll.dispose();
    super.dispose();
  }

  /// Large text can push the display out of the room above the keys.
  void _keepDisplayInView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final display = _displayKey.currentContext;
      if (display == null) return;
      Scrollable.ensureVisible(
        display,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  String? get _confirmableAmount {
    final amount = _input.outcomeIn(widget.currency).amount;
    final isRefused = widget.needsPositive && amount != null && isZeroDecimal(amount);
    return isRefused ? null : amount;
  }

  void _change(CalculatorInput input) {
    if (widget.isBusy) return;
    setState(() => _input = input);
    _keepDisplayInView();
    widget.onInputChanged?.call(input);
  }

  void _confirm() {
    final amount = _confirmableAmount;
    if (amount != null && !widget.isBusy) widget.onConfirmed(amount);
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final isShortcut = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isAltPressed;
    if (event is KeyUpEvent || isShortcut) return KeyEventResult.ignored;

    final typed = _inputAfter(event);
    if (typed != null) {
      _change(typed);
      return KeyEventResult.handled;
    }

    // On a button, Enter presses that button instead
    final isEnter = event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isEnter || !node.hasPrimaryFocus) return KeyEventResult.ignored;
    if (event is KeyDownEvent) _confirm();
    return KeyEventResult.handled;
  }

  CalculatorInput? _inputAfter(KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.backspace) return _input.withoutLast();
    if (event.logicalKey == LogicalKeyboardKey.delete) return CalculatorInput.empty;

    final character = _numpadCharacter(event.logicalKey) ?? event.character;
    if (character == null) return null;
    if (_digits.contains(character)) return _input.withDigit(character);
    if (_separators.contains(character)) return _input.withDecimalSeparator();
    final operator = _operatorsByCharacter[character];
    return operator == null ? null : _input.withOperator(operator);
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final isOnItsSide = screen.width > screen.height && screen.height < _lowScreen;

    final display = widget.displayBuilder(
      context,
      _Display(
        key: _displayKey,
        input: _input,
        currency: widget.currency,
        needsPositive: widget.needsPositive,
      ),
    );
    final pad = _NumberPad(
      input: _input,
      isEnabled: !widget.isBusy,
      onChanged: _change,
    );

    return Focus(
      autofocus: true,
      includeSemantics: false,
      onKeyEvent: _onKeyEvent,
      child: SafeArea(
        top: false,
        child: isOnItsSide ? _beside(display, pad) : _below(display, pad),
      ),
    );
  }

  /// With a mark where there is more below, as the keys leave little room on a
  /// low screen.
  Widget _scrolling(Widget display) {
    return Scrollbar(
      controller: _displayScroll,
      thumbVisibility: true,
      child: SingleChildScrollView(controller: _displayScroll, child: display),
    );
  }

  Widget _below(Widget display, Widget pad) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(child: _scrolling(display)),
        Padding(
          padding: const EdgeInsets.fromLTRB(SureSpacing.xl, SureSpacing.md, SureSpacing.xl, 0),
          child: pad,
        ),
        _confirmBar(),
      ],
    );
  }

  Widget _beside(Widget display, Widget pad) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(child: _scrolling(display)),
              _confirmBar(),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(SureSpacing.lg, 0, SureSpacing.xl, SureSpacing.xl),
            child: pad,
          ),
        ),
      ],
    );
  }

  Widget _confirmBar() {
    final failure = widget.failure;
    final canConfirm = !widget.isBusy && _confirmableAmount != null;
    return Padding(
      padding: const EdgeInsets.all(SureSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SureSpacing.md,
        children: [
          if (failure != null)
            Semantics(
              liveRegion: true,
              child: Text(failure, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          FilledButton(
            onPressed: canConfirm ? _confirm : null,
            child: BusyLabel(widget.confirmLabel, isBusy: widget.isBusy),
          ),
        ],
      ),
    );
  }
}

/// The calculation above its result. A single number is only shown once, as it
/// was typed.
class _Display extends StatelessWidget {
  final CalculatorInput input;
  final String currency;
  final bool needsPositive;

  const _Display({
    super.key,
    required this.input,
    required this.currency,
    required this.needsPositive,
  });

  String? _problem(CalculatorStrings strings, CalculatorOutcome outcome) {
    final problem = outcome.problem;
    if (problem != null) return strings.problem(problem);

    final amount = outcome.amount;
    final isZeroRefused = needsPositive && amount != null && isZeroDecimal(amount);
    // "0" can still become "0.50"
    return isZeroRefused && input.steps.isNotEmpty ? strings.needsPositive : null;
  }

  String _expression(String Function(CalculatorOperator operator) nameOf) => [
        for (final step in input.steps) ...[
          formatTypedDecimal(step.number),
          nameOf(step.operator),
        ],
        if (input.number.isNotEmpty) formatTypedDecimal(input.number),
      ].join(' ');

  @override
  Widget build(BuildContext context) {
    final strings = CalculatorStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final color = DefaultTextStyle.of(context).style.color;
    final amountStyle = SureMoney.tabular(textTheme.headlineLarge)
        .copyWith(color: color, fontWeight: FontWeight.bold);

    final outcome = input.outcomeIn(currency);
    final amount = outcome.amount;
    final problem = _problem(strings, outcome);
    final isTypedNumber = amount != null &&
        input.steps.isEmpty &&
        isSameDecimal(input.number, amount);
    final expression = isTypedNumber || input.isEmpty ? '' : _expression((o) => o.symbol);

    String shownAmount() {
      if (amount == null) return withCurrency('0', currency);
      return isTypedNumber
          ? withCurrency(formatTypedDecimal(input.number), currency)
          : formatDecimalMoney(amount, currency);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SureSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Also there while it is empty, or the keys would move
          Semantics(
            label: expression.isEmpty ? null : _expression(strings.nameOf),
            excludeSemantics: true,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Text(
                expression,
                maxLines: 1,
                style: SureMoney.tabular(textTheme.titleMedium).copyWith(color: color),
              ),
            ),
          ),
          Semantics(
            container: true,
            liveRegion: true,
            child: Stack(
              alignment: AlignmentDirectional.centerEnd,
              children: [
                ExcludeSemantics(
                  excluding: problem != null,
                  child: Opacity(
                    opacity: problem == null ? 1 : 0,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(shownAmount(), style: amountStyle),
                    ),
                  ),
                ),
                if (problem != null)
                  Text(
                    problem,
                    textAlign: TextAlign.end,
                    style: textTheme.titleMedium?.copyWith(color: color),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NumberPad extends StatelessWidget {
  static const _gap = SureSpacing.sm;
  static const _maxKeyHeight = 64.0;
  static const _keyHeightShare = 0.07;

  final CalculatorInput input;
  final bool isEnabled;
  final ValueChanged<CalculatorInput> onChanged;

  const _NumberPad({required this.input, required this.isEnabled, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final strings = CalculatorStrings.of(context);
    final keyHeight = clampDouble(
      MediaQuery.sizeOf(context).height * _keyHeightShare,
      kMinInteractiveDimension,
      _maxKeyHeight,
    );

    Widget digit(String digit) => _Key(
          text: digit,
          name: digit,
          onTap: isEnabled ? () => onChanged(input.withDigit(digit)) : null,
        );
    Widget operator(CalculatorOperator operator) => _Key(
          text: operator.symbol,
          name: strings.nameOf(operator),
          isOperator: true,
          onTap: isEnabled ? () => onChanged(input.withOperator(operator)) : null,
        );

    final rows = [
      [digit('1'), digit('2'), digit('3'), operator(CalculatorOperator.dividedBy)],
      [digit('4'), digit('5'), digit('6'), operator(CalculatorOperator.times)],
      [digit('7'), digit('8'), digit('9'), operator(CalculatorOperator.minus)],
      [
        _Key(
          text: decimalSeparator,
          name: strings.decimalSeparator,
          onTap: isEnabled ? () => onChanged(input.withDecimalSeparator()) : null,
        ),
        digit('0'),
        _Key(
          icon: Icons.backspace_outlined,
          name: strings.deleteLast,
          onTap: isEnabled ? () => onChanged(input.withoutLast()) : null,
          onLongPress: isEnabled ? () => onChanged(CalculatorInput.empty) : null,
          longPressHint: strings.clear,
        ),
        operator(CalculatorOperator.plus),
      ],
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: _gap,
      children: [
        for (final row in rows)
          SizedBox(
            height: keyHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: _gap,
              children: [for (final key in row) Expanded(child: key)],
            ),
          ),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  static const _iconSize = 26.0;

  final String text;
  final IconData? icon;

  /// Read out instead of the symbol.
  final String name;
  final bool isOperator;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? longPressHint;

  const _Key({
    this.text = '',
    this.icon,
    required this.name,
    this.isOperator = false,
    required this.onTap,
    this.onLongPress,
    this.longPressHint,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fill = isOperator ? scheme.primaryContainer : AppSurfaces.of(scheme).inset;
    final foreground = isOperator ? scheme.onPrimaryContainer : scheme.onSecondaryContainer;

    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: name,
        onLongPressHint: longPressHint,
        child: Material(
          color: fill,
          borderRadius: AppRadii.controlBorder,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            borderRadius: AppRadii.controlBorder,
            child: ExcludeSemantics(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: icon == null
                      ? Text(
                          text,
                          style: theme.textTheme.headlineSmall?.copyWith(color: foreground),
                        )
                      : Icon(icon, size: _iconSize, color: foreground),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _digits = {'0', '1', '2', '3', '4', '5', '6', '7', '8', '9'};
const _separators = {'.', ','};
const _operatorsByCharacter = {
  '+': CalculatorOperator.plus,
  '-': CalculatorOperator.minus,
  '−': CalculatorOperator.minus,
  '*': CalculatorOperator.times,
  'x': CalculatorOperator.times,
  '×': CalculatorOperator.times,
  '/': CalculatorOperator.dividedBy,
  ':': CalculatorOperator.dividedBy,
  '÷': CalculatorOperator.dividedBy,
};

// Not every keyboard sends a character for these
String? _numpadCharacter(LogicalKeyboardKey key) => switch (key) {
      LogicalKeyboardKey.numpad0 => '0',
      LogicalKeyboardKey.numpad1 => '1',
      LogicalKeyboardKey.numpad2 => '2',
      LogicalKeyboardKey.numpad3 => '3',
      LogicalKeyboardKey.numpad4 => '4',
      LogicalKeyboardKey.numpad5 => '5',
      LogicalKeyboardKey.numpad6 => '6',
      LogicalKeyboardKey.numpad7 => '7',
      LogicalKeyboardKey.numpad8 => '8',
      LogicalKeyboardKey.numpad9 => '9',
      LogicalKeyboardKey.numpadDecimal => '.',
      LogicalKeyboardKey.numpadComma => ',',
      LogicalKeyboardKey.numpadAdd => '+',
      LogicalKeyboardKey.numpadSubtract => '-',
      LogicalKeyboardKey.numpadMultiply => '*',
      LogicalKeyboardKey.numpadDivide => '/',
      _ => null,
    };
