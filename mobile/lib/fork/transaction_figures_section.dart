import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/category.dart' as models;
import '../models/transaction.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_spacing.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'api/fork_api_client.dart';
import 'decimal_text.dart';
import 'device_locale.dart';
import 'minor_units.dart';
import 'recurring_form_fields.dart';
import 'strings/transaction_edit_strings.dart';
import 'transaction_amount_field.dart';
import 'transaction_color_block.dart';
import 'transaction_edit_service.dart';
import 'transaction_figures.dart';
import 'transaction_type_tabs.dart';

/// The head of the detail page: amount and category in colour, then the name,
/// the date and the account. A date or amount that cannot be changed is shown as
/// text, with a button that says why.
class TransactionFiguresSection extends StatefulWidget {
  final TransactionFigures figures;

  /// False when the page as a whole is locked and says why.
  final bool isEditable;
  final bool isSaving;
  final models.Category? category;
  final String categoryName;

  /// Stands in for the icon of [category].
  final String? iconName;

  /// Null while the category cannot be changed.
  final VoidCallback? onPickCategory;
  final Widget nameField;

  /// Null when the account is unknown.
  final String? accountName;

  /// Fires once the server said where the transaction comes from, and with it
  /// everything else about it.
  final VoidCallback? onOriginChecked;
  final TransactionEditService? service;

  const TransactionFiguresSection({
    super.key,
    required this.figures,
    required this.isEditable,
    required this.isSaving,
    required this.category,
    required this.categoryName,
    this.iconName,
    required this.onPickCategory,
    required this.nameField,
    this.accountName,
    this.onOriginChecked,
    this.service,
  });

  @override
  State<TransactionFiguresSection> createState() => _TransactionFiguresSectionState();
}

class _TransactionFiguresSectionState extends State<TransactionFiguresSection> {
  // Entry.min_supported_date
  static const _supportedYears = 30;
  static final _lastDate = DateTime(2100);

  late final TransactionEditService _service = widget.service ?? TransactionEditService();
  final _amountFocus = FocusNode();
  bool _isChecking = false;

  TransactionFigures get _figures => widget.figures;

  @override
  void initState() {
    super.initState();
    _amountFocus.addListener(_onFocusChanged);
    if (_figures.lock == FigureLock.unknownOrigin) {
      _isChecking = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkOrigin());
    }
  }

  @override
  void dispose() {
    _amountFocus.dispose();
    super.dispose();
  }

  void _onFocusChanged() => setState(() {});

  Future<void> _checkOrigin() async {
    final id = _figures.transaction.id;
    if (!mounted || id == null) return;
    setState(() => _isChecking = true);

    final accessToken = await context.read<AuthProvider>().getValidAccessToken();
    var isAnswered = false;
    try {
      // Reading the answer records where the transaction comes from
      if (accessToken != null) {
        await _service.fetch(accessToken: accessToken, id: id);
        isAnswered = true;
      }
    } on ForkApiException {
      // The fields stay locked, with a button to try again
    }
    if (!mounted) return;
    setState(() => _isChecking = false);
    if (isAnswered) widget.onOriginChecked?.call();
  }

  void _editAmount() {
    // Unlike a request for the focus, it also brings a closed keyboard back
    _amountFocus.context?.findAncestorStateOfType<EditableTextState>()?.requestKeyboard();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final firstDate = DateTime(now.year - _supportedYears, now.month, now.day + 1);
    final current = DateTime.tryParse(_figures.date) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: current.isBefore(firstDate) ? firstDate : current,
      firstDate: firstDate,
      lastDate: _lastDate,
    );
    if (picked != null && mounted) _figures.date = toApiDate(picked);
  }

  String? _validateAmount(TransactionEditStrings strings) => switch (_figures.amountProblem) {
        null => null,
        AmountProblem.missing => strings.amountMissing,
        AmountProblem.invalid => strings.amountInvalid,
        AmountProblem.tooPrecise =>
          strings.amountTooPrecise(storedDecimalsOf(_figures.transaction.currency)),
      };

  Future<void> _explainLock(String reason) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.lock_outline),
        content: SingleChildScrollView(child: Text(reason)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).okButtonLabel),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _figures, builder: (context, _) => _content(context));

  Widget _content(BuildContext context) {
    final strings = TransactionEditStrings.of(context);
    final lock = _figures.lock;
    final isAmountLocked = !widget.isEditable || lock.locksAmount;
    final isOriginUnknown = widget.isEditable && lock == FigureLock.unknownOrigin;

    return AbsorbPointer(
      absorbing: widget.isSaving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TransactionColorBlock(
            category: widget.category,
            categoryName: widget.categoryName,
            iconName: widget.iconName,
            onPickCategory: widget.onPickCategory,
            onEditAmount: isAmountLocked || widget.isSaving ? null : _editAmount,
            tabs: isAmountLocked ? null : _typeTabs(),
            amount: isAmountLocked ? _lockedAmount(strings) : _amountField(strings),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                widget.nameField,
                _origin(strings, lock),
                if (isOriginUnknown) ..._originCheck(strings),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// When and where the money moved, and why that cannot be changed.
  Widget _origin(TransactionEditStrings strings, FigureLock lock) {
    final accountName = widget.accountName;
    final reason = widget.isEditable && lock != FigureLock.unknownOrigin
        ? strings.lockReason(lock)
        : null;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          _date(strings, isLocked: !widget.isEditable || lock.locksDate),
          if (accountName != null) ...[
            const ExcludeSemantics(child: Text('·')),
            Text(accountName),
          ],
          if (reason != null)
            IconButton(
              tooltip: strings.whyLocked,
              icon: const Icon(Icons.lock_outline, size: 20),
              onPressed: () => _explainLock(reason),
            ),
        ],
      ),
    );
  }

  List<Widget> _originCheck(TransactionEditStrings strings) => [
        RecurringHint(_isChecking ? strings.checkingOrigin : strings.originUnknown),
        if (!_isChecking)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(onPressed: _checkOrigin, child: Text(strings.tryAgain)),
          ),
      ];

  Widget _date(TransactionEditStrings strings, {required bool isLocked}) {
    final date = DateTime.tryParse(_figures.date);
    final text = date == null ? _figures.date : DateFormat.yMMMd(deviceLocale).format(date);
    if (isLocked) return Text(text);

    return MergeSemantics(
      child: Semantics(
        label: strings.date,
        child: TextButton.icon(
          onPressed: _pickDate,
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
          icon: const Icon(Icons.calendar_today, size: 18),
          label: Text(text),
        ),
      ),
    );
  }

  Widget _lockedAmount(TransactionEditStrings strings) {
    final hidden = context.watch<PrivacyProvider>().hidden;
    final transaction = _figures.transaction;
    final type = transaction.isIncome ? strings.income : strings.expense;
    final shown = MoneyMasker.mask(_signedAmountOf(transaction), hidden: hidden);
    final style = SureMoney.tabular(Theme.of(context).textTheme.headlineLarge);
    // Built here, so that the colour is the one the block sets for its text
    return Builder(
      builder: (context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: SureSpacing.lg),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            shown,
            semanticsLabel: '$type, $shown',
            style: style.copyWith(
              color: DefaultTextStyle.of(context).style.color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }

  Widget _typeTabs() {
    return TransactionTypeTabs(
      category: widget.category,
      isIncome: _figures.nature == 'income',
      onIncomeChanged: widget.isSaving
          ? null
          : (isIncome) => _figures.nature = isIncome ? 'income' : 'expense',
    );
  }

  Widget _amountField(TransactionEditStrings strings) {
    final hidesAmount = context.watch<PrivacyProvider>().hidden && !_amountFocus.hasFocus;
    return TransactionAmountField(
      controller: _figures.amountInput,
      focusNode: _amountFocus,
      currency: _figures.transaction.currency,
      validator: (_) => _validateAmount(strings),
      isEnabled: !widget.isSaving,
      isObscured: hidesAmount,
    );
  }
}

String _signedAmountOf(Transaction transaction) {
  final exact = exactAmountOf(transaction);
  final unsigned = exact == null
      ? shownAmountOf(transaction).replaceFirst('-', '')
      : formatDecimalMoney(exact, transaction.currency);
  return transaction.isIncome ? unsigned : '-$unsigned';
}
