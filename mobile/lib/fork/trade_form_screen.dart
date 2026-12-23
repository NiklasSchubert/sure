import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/accounts_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../utils/money_masker.dart';
import 'account_entry_form.dart';
import 'account_recalculation.dart';
import 'account_trade.dart';
import 'account_valuation.dart';
import 'api/fork_api_client.dart';
import 'decimal_text.dart';
import 'device_locale.dart';
import 'minor_units.dart';
import 'recurring_form_fields.dart';
import 'security_search_sheet.dart';
import 'strings/trade_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';
import 'unsaved_edits_guard.dart';

/// What the web's header calls [trade]: its label, or else its side.
String tradeActivity(AccountTrade trade, TradeStrings strings) {
  final label = trade.activityLabel;
  if (label != null && label.isNotEmpty) return strings.activity(label);
  return strings.type(isNegativeDecimal(trade.amount) ? TradeType.sell : TradeType.buy);
}

/// Enters a trade, or edits [trade].
class TradeFormScreen extends StatefulWidget {
  final String accountId;
  final String accountCurrency;
  final List<TradedSecurity> securities;
  final AccountTrade? trade;
  final TradeService service;
  final AccountRecalculations recalculations;

  /// The callbacks also run after the user left. [onSaved] gets the changed
  /// trade, or null for a new one.
  final void Function(String accessToken, AccountTrade? changed) onSaved;
  final void Function(String accessToken, String id) onDeleted;
  final void Function(String accessToken) onUncertain;

  const TradeFormScreen({
    super.key,
    required this.accountId,
    required this.accountCurrency,
    required this.securities,
    required this.trade,
    required this.service,
    required this.recalculations,
    required this.onSaved,
    required this.onDeleted,
    required this.onUncertain,
  });

  @override
  State<TradeFormScreen> createState() => _TradeFormScreenState();
}

class _TradeFormScreenState extends State<TradeFormScreen> with AccountEntryForm {
  // What the server's columns hold
  static const _quantityDecimals = 18;
  static const _quantityDigits = 16;
  static const _priceDecimals = 10;
  static const _priceDigits = 9;
  static const _feeDecimals = 4;
  static const _amountDigits = 15;
  static const _yearsAhead = 5;

  final _formKey = GlobalKey<FormState>();
  late final _quantityController = _controllerFor((trade) => absoluteDecimal(trade.quantity));
  late final _priceController = _controllerFor((trade) => trade.price);
  late final _feeController = _controllerFor((trade) => trade.fee);
  late final _amountController = _controllerFor((trade) => absoluteDecimal(trade.amount));
  late final _notesController = TextEditingController(text: widget.trade?.notes);
  late TradeType _type = widget.trade?.isSale == true ? TradeType.sell : TradeType.buy;
  late DateTime _date = widget.trade?.date ?? DateUtils.dateOnly(DateTime.now());
  late String _currency = widget.accountCurrency;
  late bool _isExcluded = widget.trade?.isExcluded ?? false;
  SecurityChoice? _security;
  TradedSecurity? _heldSecurity;
  bool _isSecurityMissing = false;

  bool get _hasShares => widget.trade?.hasShares ?? _type.hasShares;

  TextEditingController _controllerFor(String Function(AccountTrade trade) decimalOf) {
    final trade = widget.trade;
    return TextEditingController(text: trade == null ? '' : decimalInput(decimalOf(trade)));
  }

  List<TextEditingController> get _controllers => [
        _quantityController,
        _priceController,
        _feeController,
        _amountController,
        _notesController,
      ];

  bool get _hasUnsavedEdits {
    if (isBusy) return false;
    final trade = widget.trade;
    if (trade != null) return _changesTo(trade).isNotEmpty;
    return _security != null ||
        _heldSecurity != null ||
        _controllers.any((controller) => controller.text.trim().isNotEmpty);
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseSecurity() async {
    final auth = context.read<AuthProvider>();
    final choice = await showSecuritySearch(
      context,
      search: (query) async {
        final accessToken = await auth.getValidAccessToken();
        if (accessToken == null) throw const ForkApiException(401);
        return widget.service.searchSecurities(accessToken: accessToken, query: query);
      },
    );
    if (choice == null || !mounted) return;
    setState(() {
      _security = choice;
      _isSecurityMissing = false;
    });
  }

  bool _lacksSecurity() => switch (_type) {
        TradeType.buy || TradeType.sell => _security == null,
        TradeType.dividend => _heldSecurity == null,
        TradeType.interest => false,
      };

  static String _decimalOf(TextEditingController controller) =>
      parseDecimalInput(controller.text) ?? '0';

  Map<String, String> _newFields() {
    final held = _heldSecurity;
    return {
      'currency': _currency,
      if (_type.hasShares) ...{
        ...?_security?.fields,
        'qty': _decimalOf(_quantityController),
        'price': _decimalOf(_priceController),
        'fee': _decimalOf(_feeController),
      } else ...{
        if (held != null) 'security_id': held.id,
        'amount': _decimalOf(_amountController),
      },
    };
  }

  Map<String, Object> _changesTo(AccountTrade trade) {
    final quantity = _decimalOf(_quantityController);
    final price = _decimalOf(_priceController);
    final fee = _decimalOf(_feeController);
    final amount = _decimalOf(_amountController);
    final notes = _notesController.text.trim();
    final isSale = _type == TradeType.sell;

    final changesShares = trade.hasShares &&
        (isSale != trade.isSale ||
            !isSameDecimal(quantity, absoluteDecimal(trade.quantity)) ||
            !isSameDecimal(price, trade.price) ||
            !isSameDecimal(fee, trade.fee));
    final changesAmount =
        !trade.hasShares && !isSameDecimal(amount, absoluteDecimal(trade.amount));
    return {
      if (!DateUtils.isSameDay(_date, trade.date)) 'date': isoDate(_date),
      if (changesShares) ...{
        'nature': isSale ? 'inflow' : 'outflow',
        'qty': quantity,
        'price': price,
        'fee': fee,
      },
      if (changesAmount) 'amount': amount,
      if (notes != trade.notes) 'notes': notes,
      if (_isExcluded != trade.isExcluded) 'excluded': _isExcluded,
    };
  }

  Future<void> _save() async {
    if (isBusy) return;
    final trade = widget.trade;
    final isSecurityMissing = trade == null && _lacksSecurity();
    setState(() => _isSecurityMissing = isSecurityMissing);
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid || isSecurityMissing) return;

    final strings = TradeStrings.of(context);
    if (trade == null) {
      final type = _type;
      final date = _date;
      final fields = _newFields();
      await _write(
        strings,
        (accessToken) => widget.service.create(
          accessToken: accessToken,
          accountId: widget.accountId,
          type: type,
          date: date,
          fields: fields,
        ),
        onDone: (accessToken, _) => widget.onSaved(accessToken, null),
      );
      return;
    }

    final changes = _changesTo(trade);
    if (changes.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    await _write(
      strings,
      (accessToken) => widget.service.update(
        accessToken: accessToken,
        accountId: widget.accountId,
        id: trade.id,
        changes: changes,
      ),
      onDone: widget.onSaved,
    );
  }

  Future<void> _write<T>(
    TradeStrings strings,
    Future<T> Function(String accessToken) request, {
    required void Function(String accessToken, T answer) onDone,
    String? outcome,
  }) {
    return submit(
      strings,
      onUncertain: widget.onUncertain,
      (accessToken) async {
        final answer = await widget.recalculations.write(
          accessToken: accessToken,
          accountIds: {widget.accountId},
          request: () => request(accessToken),
        );
        onDone(accessToken, answer);
        return outcome ?? strings.saved;
      },
    );
  }

  Future<void> _delete(AccountTrade trade) async {
    if (isBusy) return;
    final strings = TradeStrings.of(context);
    final hideAmounts = context.read<PrivacyProvider>().hidden;
    final amount = formatDecimalMoney(absoluteDecimal(trade.amount), trade.currency);
    final confirmed = await confirmEntryDeletion(
      context,
      question: strings.deleteQuestion,
      details: [
        [
          tradeActivity(trade, strings),
          if (trade.security case final security?) security.label,
        ].join(' · '),
        [
          DateFormat.yMMMd(deviceLocale).format(trade.date),
          if (trade.hasShares) formatDecimal(absoluteDecimal(trade.quantity)),
          MoneyMasker.mask(amount, hidden: hideAmounts),
        ].join(' · '),
        if (trade.notes.isNotEmpty) '${strings.notes}: ${trade.notes}',
        strings.cannotUndo,
      ],
    );
    if (!confirmed || !mounted) return;

    await _write(
      strings,
      (accessToken) => widget.service.delete(accessToken: accessToken, id: trade.id),
      onDone: (accessToken, _) => widget.onDeleted(accessToken, trade.id),
      outcome: strings.deleted,
    );
  }

  Map<String, String> _currencyOptions(BuildContext context) {
    final accountCurrencies = context.read<AccountsProvider>().accounts.map((a) => a.currency);
    final offered = {widget.accountCurrency, ...accountCurrencies, ...recurringCurrencies};
    return {for (final currency in offered) currency: currency};
  }

  Widget _select<T>(
    String label,
    T selected,
    Map<T, String> options,
    ValueChanged<T> onSelected, {
    bool enabled = true,
    String? error,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: IgnorePointer(
        ignoring: !enabled,
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: RecurringSelect<T>(
            label: label,
            selected: selected,
            options: options,
            onSelected: onSelected,
            error: error,
          ),
        ),
      ),
    );
  }

  List<Widget> _newTradeFields(TradeStrings strings) => [
        _select(
          strings.tradeType,
          _type,
          {for (final type in TradeType.values) type: strings.type(type)},
          (type) => setState(() {
            _type = type;
            _isSecurityMissing = false;
          }),
        ),
        if (_type.hasShares)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: RecurringTapField(
              label: strings.security,
              text: _security?.label ?? strings.chooseSecurity,
              icon: Icons.search,
              onTap: _chooseSecurity,
              error: _isSecurityMissing ? strings.chooseSecurity : null,
            ),
          )
        else if (_type == TradeType.dividend && widget.securities.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              strings.noSecuritiesHeld,
              style: TextStyle(
                color: _isSecurityMissing ? Theme.of(context).colorScheme.error : null,
              ),
            ),
          )
        else
          _select<TradedSecurity?>(
            _type == TradeType.interest ? strings.securityOptional : strings.security,
            _heldSecurity,
            {
              null: _type == TradeType.interest ? strings.noSecurity : strings.chooseSecurity,
              for (final security in widget.securities) security: security.label,
            },
            (security) => setState(() {
              _heldSecurity = security;
              _isSecurityMissing = false;
            }),
            error: _isSecurityMissing ? strings.chooseSecurity : null,
          ),
      ];

  List<Widget> _shareFields(TradeStrings strings, {required bool enabled}) {
    final trade = widget.trade;
    final priceCurrency = trade?.priceCurrency ?? _currency;
    return [
      if (trade != null)
        _select(
          strings.tradeType,
          _type,
          {for (final type in [TradeType.buy, TradeType.sell]) type: strings.type(type)},
          (type) => setState(() => _type = type),
          enabled: enabled,
        ),
      DecimalField(
        key: const ValueKey('quantity'),
        controller: _quantityController,
        label: strings.quantity,
        enabled: enabled,
        validator: (text) => decimalProblem(
          text ?? '',
          strings,
          decimals: _quantityDecimals,
          digits: _quantityDigits,
          mayBeZero: false,
        ),
      ),
      DecimalField(
        key: const ValueKey('price'),
        controller: _priceController,
        label: strings.price,
        suffix: priceCurrency,
        enabled: enabled,
        validator: (text) => decimalProblem(
          text ?? '',
          strings,
          decimals: _priceDecimals,
          digits: _priceDigits,
          // Shares can have come for free, but the server takes none as new
          mayBeZero: trade != null,
        ),
      ),
      DecimalField(
        key: const ValueKey('fee'),
        controller: _feeController,
        label: strings.fee,
        suffix: priceCurrency,
        enabled: enabled,
        validator: (text) {
          final fee = (text ?? '').trim();
          if (fee.isEmpty) return null;
          return decimalProblem(fee, strings, decimals: _feeDecimals, digits: _amountDigits);
        },
      ),
    ];
  }

  Widget _amountField(TradeStrings strings, {required bool enabled}) {
    final trade = widget.trade;
    final currency = trade?.currency ?? _currency;
    final initialText = trade == null ? null : decimalInput(absoluteDecimal(trade.amount));
    return DecimalField(
      key: const ValueKey('amount'),
      controller: _amountController,
      label: strings.amount,
      suffix: currency,
      enabled: enabled,
      validator: (text) => text == initialText
          ? null
          : decimalProblem(
              text ?? '',
              strings,
              decimals: storedDecimalsOf(currency),
              digits: _amountDigits,
              mayBeZero: trade != null,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: _controllers,
      hasUnsavedEdits: () => _hasUnsavedEdits,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final strings = TradeStrings.of(context);
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final trade = widget.trade;
    final error = formError;
    final canChangeFigures = trade == null || !trade.isLinked;
    final today = DateUtils.dateOnly(DateTime.now());

    return Scaffold(
      appBar: AppBar(
        title: SyncStatusTitle(title: trade == null ? strings.newTrade : strings.editTrade),
      ),
      // Nothing may open on top of the form while it saves
      body: AbsorbPointer(
        absorbing: isBusy,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16).aboveSystemBar(context),
            children: [
              if (trade == null)
                // One child, so a problem shown here does not shift the fields below
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _newTradeFields(strings),
                )
              else
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(trade.security?.label ?? tradeActivity(trade, strings)),
                  subtitle: trade.security == null ? null : Text(tradeActivity(trade, strings)),
                ),
              if (!canChangeFigures) ...[RecurringHint(strings.linkedHint), const SizedBox(height: 16)],
              if (_hasShares)
                ..._shareFields(strings, enabled: canChangeFigures)
              else
                _amountField(strings, enabled: canChangeFigures),
              if (trade == null)
                _select(
                  strings.currency,
                  _currency,
                  _currencyOptions(context),
                  (currency) => setState(() => _currency = currency),
                ),
              EntryDateField(
                label: strings.date,
                date: _date,
                lastDate: DateTime(today.year + _yearsAhead, today.month, today.day),
                enabled: canChangeFigures,
                onPicked: (date) => setState(() => _date = date),
              ),
              if (trade != null) ...[
                TextFormField(
                  controller: _notesController,
                  minLines: 2,
                  maxLines: 5,
                  decoration: InputDecoration(labelText: strings.notes),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(strings.exclude),
                  subtitle: Text(strings.excludeHint),
                  value: _isExcluded,
                  onChanged: (isExcluded) => setState(() => _isExcluded = isExcluded),
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: 16),
                Text(error, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 24),
              FilledButton(onPressed: isBusy ? null : _save, child: Text(l.commonSave)),
              if (trade != null)
                TextButton(
                  onPressed: isBusy ? null : () => _delete(trade),
                  style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                  child: Text(l.commonDelete),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
