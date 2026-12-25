import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/budget.dart';
import '../models/category.dart' as models;
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'api/fork_api_client.dart';
import 'budget_failure.dart';
import 'budget_money.dart';
import 'budget_move_rules.dart';
import 'budget_move_service.dart';
import 'busy.dart';
import 'category_avatar.dart';
import 'category_picker_sheet.dart';
import 'form_sheet.dart';
import 'minor_units.dart';
import 'recurring_form_fields.dart';
import 'sheet_body.dart';
import 'strings/budget_strings.dart';
import 'strings/category_strings.dart';
import 'unsaved_edits_guard.dart';

/// Moves budgeted money between two of [categories], all of one budget.
/// [opened] is where the user started: it gives the money, unless it is the
/// one in need of some. [onChanged] is called whenever the amounts shown may be
/// out of date, even after the sheet was dismissed.
Future<void> showBudgetMoveSheet(
  BuildContext context, {
  required BudgetCategory opened,
  required List<BudgetCategory> categories,
  required Future<String?> Function() accessToken,
  required VoidCallback onChanged,
  BudgetMoveService? service,
}) {
  return showFormSheet<void>(
    context,
    useSafeArea: true,
    builder: (context) => _BudgetMoveSheet(
      opened: opened,
      rules: BudgetMoveRules(categories),
      accessToken: accessToken,
      onChanged: onChanged,
      service: service ?? BudgetMoveService(),
    ),
  );
}

/// What came of a move. One that [isOutdated] left the sheet with old amounts.
typedef _MoveOutcome = ({String message, bool isOutdated});

class _BudgetMoveSheet extends StatefulWidget {
  final BudgetCategory opened;
  final BudgetMoveRules rules;
  final Future<String?> Function() accessToken;
  final VoidCallback onChanged;
  final BudgetMoveService service;

  const _BudgetMoveSheet({
    required this.opened,
    required this.rules,
    required this.accessToken,
    required this.onChanged,
    required this.service,
  });

  @override
  State<_BudgetMoveSheet> createState() => _BudgetMoveSheetState();
}

class _BudgetMoveSheetState extends State<_BudgetMoveSheet> {
  final _amount = TextEditingController();
  BudgetCategory? _source;
  BudgetCategory? _target;
  bool _showErrors = false;
  bool _isMoving = false;
  String? _failure;

  String get _currency => widget.opened.currency;

  @override
  void initState() {
    super.initState();
    final opened = widget.opened;
    final canGive = widget.rules.sources.any((source) => source.id == opened.id);
    if (canGive && !opened.isOverBudget) {
      _source = opened;
    } else {
      _target = opened;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  List<BudgetCategory> get _targets {
    final source = _source;
    return source == null ? widget.rules.categories : widget.rules.targetsFor(source);
  }

  void _selectSource(BudgetCategory source) {
    setState(() {
      _source = source;
      final targetStillFits = _targets.any((target) => target.id == _target?.id);
      if (!targetStillFits) _target = null;
    });
  }

  String? _amountError(BudgetAmountInput input, BudgetStrings strings) {
    final source = _source;
    return switch (input) {
      BudgetAmountProblem.tooPrecise =>
        strings.amountTooPrecise(storedDecimalsOf(_currency)),
      BudgetAmountProblem.invalid || BudgetMoney(cents: 0) =>
        _showErrors ? strings.moveAmountNotValid : null,
      BudgetMoney(:final cents) =>
        source != null && cents > widget.rules.movableCents(source) ? strings.moveTooMuch : null,
    };
  }

  Future<void> _move() async {
    if (_isMoving) return;

    final strings = BudgetStrings.of(context);
    final input = BudgetMoney.parse(_amount.text, _currency);
    final source = _source;
    final target = _target;
    final isIncomplete =
        input is! BudgetMoney || input.cents == 0 || source == null || target == null;
    if (isIncomplete || _amountError(input, strings) != null) {
      setState(() => _showErrors = true);
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    setState(() {
      _isMoving = true;
      _failure = null;
    });
    final outcome = await _send(input, source, target, strings);
    if (outcome.isOutdated) widget.onChanged();

    // A dismissed sheet stays mounted while it slides away
    final isOpen = route?.isCurrent ?? false;
    if (isOpen && !outcome.isOutdated) {
      setState(() {
        _isMoving = false;
        _failure = outcome.message;
      });
      return;
    }

    messenger.showSnackBar(SnackBar(content: Text(outcome.message)));
    if (isOpen) navigator.pop();
  }

  Future<_MoveOutcome> _send(
    BudgetMoney money,
    BudgetCategory source,
    BudgetCategory target,
    BudgetStrings strings,
  ) async {
    final token = await widget.accessToken();
    if (token == null) return (message: strings.signInAgain, isOutdated: false);

    try {
      await widget.service.move(
        accessToken: token,
        budgetId: source.budgetId,
        fromId: source.id,
        toId: target.id,
        amount: money.amount,
      );
      return (message: strings.moneyMoved, isOutdated: true);
    } on ForkApiException catch (e) {
      // The sheet checked the amount against what it knew
      if (e.errorCode == 'insufficient_funds') {
        return (message: strings.sourceHasLess, isOutdated: true);
      }
      final message = budgetFailureMessage(
        e,
        strings,
        unsupported: strings.moveUnsupported,
        fallback: strings.moveFailed,
      );
      return (message: message, isOutdated: e.mayHaveChangedBudget);
    }
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: [_amount],
      hasUnsavedEdits: () => !_isMoving && _amount.text.trim().isNotEmpty,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final strings = BudgetStrings.of(context);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final failure = _failure;

    String format(int cents) =>
        MoneyMasker.mask(BudgetMoney(cents, _currency).format(), hidden: hideAmounts);
    String available(BudgetCategory category) =>
        strings.available(format(widget.rules.movableCents(category)));

    final source = _source;
    final target = _target;

    return SheetBody(
      title: strings.moveMoney,
      children: [
        _CategoryField(
          key: const ValueKey('budget-move-source'),
          label: strings.moveFrom,
          pickerTitle: strings.moveSourceTitle,
          categories: widget.rules.categories,
          choices: widget.rules.sources,
          selected: source,
          hint: source == null ? null : available(source),
          error: _showErrors && source == null ? strings.chooseCategory : null,
          onSelected: _isMoving ? null : _selectSource,
        ),
        const SizedBox(height: 16),
        _CategoryField(
          key: const ValueKey('budget-move-target'),
          label: strings.moveTo,
          pickerTitle: strings.moveTargetTitle,
          categories: widget.rules.categories,
          choices: _targets,
          selected: target,
          error: _showErrors && target == null ? strings.chooseCategory : null,
          onSelected: _isMoving ? null : (category) => setState(() => _target = category),
        ),
        const SizedBox(height: 16),
        ValueListenableBuilder(
          valueListenable: _amount,
          builder: (context, input, _) {
            final amount = BudgetMoney.parse(input.text, _currency);
            final error = _amountError(amount, strings);
            final movedCents = amount is BudgetMoney && error == null ? amount.cents : 0;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _amount,
                  autofocus: true,
                  enabled: !_isMoving,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: strings.moveAmount, errorText: error),
                  onSubmitted: (_) => _move(),
                ),
                const SizedBox(height: 16),
                for (final (category, change) in [(source, -movedCents), (target, movedCents)])
                  if (category != null)
                    _PreviewRow(
                      name: category.name,
                      before: format(category.budgetedSpendingCents ?? 0),
                      after: format((category.budgetedSpendingCents ?? 0) + change),
                    ),
              ],
            );
          },
        ),
        if (failure != null) ...[
          const SizedBox(height: 8),
          Text(failure, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _isMoving ? null : _move,
          child: BusyLabel(strings.move, isBusy: _isMoving),
        ),
      ],
    );
  }
}

/// [line] under its own id, which the picker hands back, among the [lines] of
/// its budget.
models.Category _categoryOf(BudgetCategory line, List<BudgetCategory> lines) {
  final parent =
      lines.where((other) => other.category.id == line.parentCategoryId).firstOrNull;
  return models.Category(
    id: line.id,
    name: line.name,
    color: line.category.color,
    icon: line.category.lucideIcon,
    parent: parent == null ? null : _categoryOf(parent, lines),
  );
}

class _CategoryField extends StatelessWidget {
  final String label;
  final String pickerTitle;

  /// All of the budget.
  final List<BudgetCategory> categories;

  /// Those of [categories] that can be chosen.
  final List<BudgetCategory> choices;
  final BudgetCategory? selected;
  final String? hint;
  final String? error;

  /// Null while the choice cannot be changed.
  final ValueChanged<BudgetCategory>? onSelected;

  const _CategoryField({
    super.key,
    required this.label,
    required this.pickerTitle,
    required this.categories,
    required this.choices,
    required this.selected,
    this.hint,
    required this.error,
    required this.onSelected,
  });

  Future<void> _choose(BuildContext context, ValueChanged<BudgetCategory> onSelected) async {
    final picked = await showCategoryPicker(
      context,
      categories: [for (final choice in choices) _categoryOf(choice, categories)],
      selectedCategoryId: selected?.id,
      offersUncategorized: false,
      offersNew: false,
      title: pickerTitle,
    );
    final chosen = choices.where((choice) => choice.id == picked?.categoryId).firstOrNull;
    if (chosen != null && context.mounted) onSelected(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final onSelected = this.onSelected;
    final selected = this.selected;
    final category = selected == null ? null : _categoryOf(selected, categories);
    final hint = this.hint;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RecurringTapField(
          label: label,
          text: category?.displayName ?? CategoryStrings.of(context).chooseCategory,
          leading: category == null
              ? null
              : CategoryAvatar(category: category, size: categoryFieldAvatarSize),
          icon: Icons.arrow_drop_down,
          onTap: onSelected == null ? null : () => _choose(context, onSelected),
          error: error,
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(SureSpacing.lg, SureSpacing.xs, SureSpacing.lg, 0),
            child: Text(
              hint,
              style: SureMoney.tabular(
                Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: SureColors.of(context).palette.textSecondary,
                    ),
              ),
            ),
          ),
      ],
    );
  }
}

class _PreviewRow extends StatelessWidget {
  final String name;
  final String before;
  final String after;

  const _PreviewRow({required this.name, required this.before, required this.after});

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: SureSpacing.lg,
        children: [
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          Text('$before → $after', style: SureMoney.tabular(style)),
        ],
      ),
    );
  }
}
