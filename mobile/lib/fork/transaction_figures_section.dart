import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../utils/money_masker.dart';
import '../widgets/sure_segmented_control.dart';
import 'api/fork_api_client.dart';
import 'decimal_text.dart';
import 'device_locale.dart';
import 'minor_units.dart';
import 'recurring_form_fields.dart';
import 'strings/transaction_edit_strings.dart';
import 'transaction_edit_service.dart';
import 'transaction_figures.dart';

/// Date, type and amount in the form of the detail page. What cannot be
/// changed is shown as text, with the reason below.
class TransactionFiguresSection extends StatefulWidget {
  final TransactionFigures figures;

  /// False when the page as a whole is locked and says why.
  final bool isEditable;
  final bool isSaving;
  final TransactionEditService? service;

  const TransactionFiguresSection({
    super.key,
    required this.figures,
    required this.isEditable,
    required this.isSaving,
    this.service,
  });

  @override
  State<TransactionFiguresSection> createState() => _TransactionFiguresSectionState();
}

class _TransactionFiguresSectionState extends State<TransactionFiguresSection>
    with AutomaticKeepAliveClientMixin {
  // Entry.min_supported_date
  static const _supportedYears = 30;
  static final _lastDate = DateTime(2100);

  late final TransactionEditService _service = widget.service ?? TransactionEditService();
  final _amountFocus = FocusNode();
  bool _isChecking = false;

  TransactionFigures get _figures => widget.figures;

  // The page's form only validates fields that were not scrolled away
  @override
  bool get wantKeepAlive => true;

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
    try {
      // Reading the answer records where the transaction comes from
      if (accessToken != null) await _service.fetch(accessToken: accessToken, id: id);
    } on ForkApiException {
      // The fields stay locked, with a button to try again
    }
    if (mounted) setState(() => _isChecking = false);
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

  String? _reason(FigureLock lock, TransactionEditStrings strings) {
    final isCheckingOrigin = lock == FigureLock.unknownOrigin && _isChecking;
    return isCheckingOrigin ? strings.checkingOrigin : strings.lockReason(lock);
  }

  String? _validateAmount(TransactionEditStrings strings) => switch (_figures.amountProblem) {
        null => null,
        AmountProblem.missing => strings.amountMissing,
        AmountProblem.invalid => strings.amountInvalid,
        AmountProblem.tooPrecise =>
          strings.amountTooPrecise(storedDecimalsOf(_figures.transaction.currency)),
      };

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(listenable: _figures, builder: (context, _) => _content(context));
  }

  Widget _content(BuildContext context) {
    final strings = TransactionEditStrings.of(context);
    final lock = _figures.lock;
    final reason = widget.isEditable ? _reason(lock, strings) : null;
    final canRetry = lock == FigureLock.unknownOrigin && !_isChecking;

    return AbsorbPointer(
      absorbing: widget.isSaving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          _dateField(strings, isLocked: !widget.isEditable || lock.locksDate),
          if (!widget.isEditable || lock.locksAmount)
            ..._lockedAmount(strings)
          else ...[
            _typeSwitch(strings),
            _amountField(strings),
          ],
          if (reason != null) RecurringHint(reason),
          if (reason != null && canRetry)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(onPressed: _checkOrigin, child: Text(strings.tryAgain)),
            ),
        ],
      ),
    );
  }

  Widget _dateField(TransactionEditStrings strings, {required bool isLocked}) {
    final date = DateTime.tryParse(_figures.date);
    final text = date == null ? _figures.date : DateFormat.yMMMd(deviceLocale).format(date);
    if (isLocked) return _LockedField(label: strings.date, icon: Icons.calendar_today, text: text);

    return RecurringTapField(
      label: strings.date,
      text: text,
      leadingIcon: Icons.calendar_today,
      onTap: _pickDate,
    );
  }

  List<Widget> _lockedAmount(TransactionEditStrings strings) {
    final hidden = context.watch<PrivacyProvider>().hidden;
    final transaction = _figures.transaction;
    final exact = exactAmountOf(transaction);
    final amount = exact == null
        ? shownAmountOf(transaction)
        : formatDecimalMoney(exact, transaction.currency);
    return [
      _LockedField(
        label: strings.type,
        icon: Icons.swap_vert,
        text: transaction.isIncome ? strings.income : strings.expense,
      ),
      _LockedField(
        label: strings.amount,
        icon: Icons.payments_outlined,
        text: MoneyMasker.mask(amount, hidden: hidden),
      ),
    ];
  }

  Widget _typeSwitch(TransactionEditStrings strings) {
    return SureSegmentedControl<String>(
      selected: _figures.nature,
      onChanged: (nature) => _figures.nature = nature,
      segments: [
        SureSegment(
          value: 'expense',
          label: strings.expense,
          icon: const Icon(Icons.arrow_downward),
        ),
        SureSegment(
          value: 'income',
          label: strings.income,
          icon: const Icon(Icons.arrow_upward),
        ),
      ],
    );
  }

  Widget _amountField(TransactionEditStrings strings) {
    final hidesAmount = context.watch<PrivacyProvider>().hidden && !_amountFocus.hasFocus;
    return TextFormField(
      controller: _figures.amountInput,
      focusNode: _amountFocus,
      enabled: !widget.isSaving,
      obscureText: hidesAmount,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (_) => _validateAmount(strings),
      decoration: InputDecoration(
        labelText: strings.amount,
        prefixIcon: const Icon(Icons.payments_outlined),
        suffixText: _figures.transaction.currency,
      ),
    );
  }
}

class _LockedField extends StatelessWidget {
  final String label;
  final IconData icon;
  final String text;

  const _LockedField({required this.label, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final subdued = SureColors.of(context).palette.textSubdued;
    return InputDecorator(
      decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon), enabled: false),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: subdued),
      ),
    );
  }
}
