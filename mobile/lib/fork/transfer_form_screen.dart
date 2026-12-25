import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../models/account.dart';
import '../providers/accounts_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../services/connectivity_service.dart';
import '../utils/money_masker.dart';
import 'account_recalculation.dart';
import 'amount_input.dart';
import 'minor_units.dart';
import 'api/fork_api_client.dart';
import 'form_page.dart';
import 'recurring_form_fields.dart';
import 'session.dart';
import 'strings/transfer_strings.dart';
import 'sync_status.dart';
import 'transfer_amount.dart';
import 'transfer_amount_field.dart';
import 'transfer_failure.dart';
import 'transfer_publisher.dart';
import 'transfer_service.dart';
import 'transfer_tags_field.dart';
import 'unanswered_transfer_store.dart';

sealed class _Rate {
  const _Rate();
}

/// Not needed, or the server could not be asked.
class _NoRate extends _Rate {
  const _NoRate();
}

class _LoadingRate extends _Rate {
  const _LoadingRate();
}

class _KnownRate extends _Rate {
  final String rate;

  const _KnownRate(this.rate);
}

class _MissingRate extends _Rate {
  const _MissingRate();
}

/// Moves money between two of the user's accounts.
class TransferFormScreen extends StatefulWidget {
  final String? fromAccountId;
  final TransferService? service;
  final TransferPublisher? publisher;
  final AccountRecalculations? recalculations;
  final DateTime Function() clock;

  const TransferFormScreen({
    super.key,
    this.fromAccountId,
    this.service,
    this.publisher,
    this.recalculations,
    this.clock = DateTime.now,
  });

  @override
  State<TransferFormScreen> createState() => _TransferFormScreenState();
}

class _TransferFormScreenState extends State<TransferFormScreen> {
  late final TransferService _service = widget.service ?? TransferService();

  /// The server books requests with the same key only once.
  String _idempotencyKey = const Uuid().v4();
  late final UnansweredTransferStore _store;

  final _amount = TextEditingController();
  final _received = TextEditingController();
  final _sourceFee = TextEditingController();
  final _destinationFee = TextEditingController();
  final _notes = TextEditingController();
  final _fromKey = GlobalKey();
  final _toKey = GlobalKey();
  final _amountKey = GlobalKey();
  final _receivedKey = GlobalKey();
  final _sourceFeeKey = GlobalKey();
  final _destinationFeeKey = GlobalKey();

  late String? _fromId = widget.fromAccountId;
  String? _toId;
  Set<String> _tagIds = const {};
  late DateTime _date = DateUtils.dateOnly(widget.clock());

  _Rate _rate = const _NoRate();
  int _latestRateRequest = 0;

  /// Sent without getting an answer, so it may have been booked. Only sending
  /// the very same again tells.
  Map<String, Object?>? _unanswered;
  bool _isRestoring = true;
  bool _isSaving = false;
  bool _showsFieldErrors = false;
  String? _saveError;

  List<TextEditingController> get _controllers =>
      [_amount, _received, _sourceFee, _destinationFee, _notes];

  List<Account> get _accounts => context.read<AccountsProvider>().accounts;
  Account? get _from => _accountWith(_fromId);
  Account? get _to => _accountWith(_toId);

  Account? _accountWith(String? id) =>
      _accounts.where((account) => account.id == id).firstOrNull;

  bool get _hasTwoCurrencies {
    final from = _from;
    final to = _to;
    return from != null && to != null && from.currency != to.currency;
  }

  bool get _hasEntries =>
      _tagIds.isNotEmpty || _controllers.any((controller) => controller.text.trim().isNotEmpty);

  @override
  void initState() {
    super.initState();
    for (final controller in _controllers) {
      controller.addListener(_onEdited);
    }
    final userId = context.read<AuthProvider>().user?.id ?? Session.current.userId ?? '';
    _store = UnansweredTransferStore(userId: userId);
    unawaited(_restore());
  }

  Future<void> _restore() async {
    final unanswered = await _store.load();
    if (!mounted) return;
    if (unanswered != null) _fill(unanswered);
    setState(() {
      _isRestoring = false;
      _unanswered = unanswered;
    });
  }

  void _fill(Map<String, Object?> fields) {
    void enter(TextEditingController field, String name) {
      final amount = fields[name];
      if (amount is String) field.text = amountInputText(amount);
    }

    enter(_amount, 'amount');
    enter(_received, 'received_amount');
    enter(_sourceFee, 'source_fee_amount');
    enter(_destinationFee, 'destination_fee_amount');
    _notes.text = fields['notes']?.toString() ?? '';
    _fromId = fields['from_account_id']?.toString();
    _toId = fields['to_account_id']?.toString();
    _date = DateTime.tryParse('${fields['date']}') ?? _date;
    final tagIds = fields['tag_ids'];
    _tagIds = tagIds is List ? tagIds.whereType<String>().toSet() : const {};
    _idempotencyKey = fields['idempotency_key']?.toString() ?? _idempotencyKey;
  }

  Future<void> _startOver() async {
    final strings = TransferStrings.of(context);
    final discards = await _ask(
      title: strings.discardQuestion,
      explanation: strings.discardUnfinishedWarning,
      confirm: strings.discard,
    );
    if (!discards || _isSaving) return;
    await _store.clear();
    if (!mounted) return;
    for (final controller in _controllers) {
      controller.clear();
    }
    setState(() {
      _unanswered = null;
      _saveError = null;
      _tagIds = const {};
      // The old key would answer with the old transfer
      _idempotencyKey = const Uuid().v4();
    });
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _onEdited() => setState(() {});

  void _setAccounts({required String? fromId, required String? toId}) {
    final previousCurrencies = (_from?.currency, _to?.currency);
    setState(() {
      _fromId = fromId;
      _toId = toId;
    });
    if (previousCurrencies == (_from?.currency, _to?.currency)) return;
    _received.clear();
    unawaited(_loadRate());
  }

  void _setDate(DateTime date) {
    setState(() => _date = date);
    unawaited(_loadRate());
  }

  Future<void> _loadRate() async {
    final request = ++_latestRateRequest;
    final from = _from;
    final to = _to;
    if (from == null || to == null || !_hasTwoCurrencies) {
      setState(() => _rate = const _NoRate());
      return;
    }

    setState(() => _rate = const _LoadingRate());
    final found = await _findRate(from.currency, to.currency, _apiDate(_date));
    if (mounted && request == _latestRateRequest) setState(() => _rate = found);
  }

  Future<_Rate> _findRate(String from, String to, String date) async {
    final accessToken = await context.read<AuthProvider>().getValidAccessToken();
    if (accessToken == null) return const _NoRate();
    try {
      final rate = await _service.findRate(
        accessToken: accessToken,
        from: from,
        to: to,
        date: date,
      );
      return rate == null ? const _MissingRate() : _KnownRate(rate);
    } on ForkApiException {
      return const _NoRate();
    }
  }

  static String _apiDate(DateTime date) => DateFormat('yyyy-MM-dd', 'en').format(date);

  String? _amountError(TextEditingController field, Account? account, TransferStrings strings) {
    final currency = account?.currency ?? '';
    final amount = canonicalTransferAmount(field.text, currency);
    final isValid = amount != null && !isZeroAmount(amount);
    return isValid ? null : strings.amountInvalid(storedDecimalsOf(currency));
  }

  String? _receivedError(TransferStrings strings) {
    if (!_hasTwoCurrencies) return null;
    if (_received.text.trim().isEmpty) return _rate is _MissingRate ? strings.rateMissing : null;
    return _amountError(_received, _to, strings);
  }

  String? _feeError(TextEditingController field, Account? account, TransferStrings strings) {
    final isZero = canonicalTransferAmount(field.text, account?.currency ?? '') == '0';
    return field.text.trim().isEmpty || isZero ? null : _amountError(field, account, strings);
  }

  String? _accountError(Account? account, TransferStrings strings) =>
      account == null ? strings.accountMissing : null;

  Map<GlobalKey, String?> _errors(TransferStrings strings) => {
        _fromKey: _accountError(_from, strings),
        _toKey: _accountError(_to, strings),
        _amountKey: _amountError(_amount, _from, strings),
        _receivedKey: _receivedError(strings),
        _sourceFeeKey: _feeError(_sourceFee, _from, strings),
        _destinationFeeKey: _feeError(_destinationFee, _to, strings),
      };

  Map<String, Object?> _fields() {
    final from = _from;
    final to = _to;
    if (from == null || to == null) throw StateError('Both accounts are checked before');

    String? entered(TextEditingController field, String currency) =>
        field.text.trim().isEmpty ? null : canonicalTransferAmount(field.text, currency);
    final optional = {
      if (_hasTwoCurrencies) 'received_amount': entered(_received, to.currency),
      'source_fee_amount': entered(_sourceFee, from.currency),
      'destination_fee_amount': entered(_destinationFee, to.currency),
      'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
    };

    return {
      'from_account_id': from.id,
      'to_account_id': to.id,
      'amount': canonicalTransferAmount(_amount.text, from.currency),
      'date': _apiDate(_date),
      for (final MapEntry(:key, :value) in optional.entries)
        if (value != null) key: value,
      if (_tagIds.isNotEmpty) 'tag_ids': _tagIds.toList(),
      'idempotency_key': _idempotencyKey,
    };
  }

  Future<void> _save() async {
    if (_isSaving || _isRestoring) return;
    final strings = TransferStrings.of(context);
    final unanswered = _unanswered;
    final errors = _errors(strings);
    if (unanswered == null && errors.values.any((error) => error != null)) {
      setState(() {
        _showsFieldErrors = true;
        _saveError = strings.checkFields;
      });
      scrollToFirstError(errors);
      return;
    }
    if (context.read<ConnectivityService>().isOffline) {
      setState(() => _saveError = unanswered == null ? strings.offlineCreate : strings.offline);
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    final auth = context.read<AuthProvider>();
    final publisher = widget.publisher ?? TransferPublisher.of(context);
    final recalculations = widget.recalculations ?? AccountRecalculations.of(context);
    final fields = unanswered ?? _fields();
    final accountIds = {'${fields['from_account_id']}', '${fields['to_account_id']}'};
    setState(() {
      _isSaving = true;
      _saveError = null;
    });

    final accessToken = await auth.getValidAccessToken();
    if (accessToken == null) {
      _stopSaving(error: strings.signInAgain, unanswered: unanswered);
      return;
    }

    void close(String message) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
      if (route == null || !route.isActive) return;
      route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
    }

    try {
      final created = await recalculations.write(
        accessToken: accessToken,
        accountIds: accountIds,
        request: () async {
          // Before sending, as the app can be killed while it waits
          await _store.save(fields);
          return _service.create(accessToken: accessToken, fields: fields);
        },
      );
      await _store.clear();
      await publisher.publish(accessToken: accessToken, details: created);
      close(strings.created);
    } on ForkApiException catch (e) {
      // The key is new, so only a transfer from this form can hold it
      if (e.statusCode == 409) {
        await _store.clear();
        await publisher.publishUnanswered(accessToken: accessToken);
        unawaited(recalculations.recalculate(accessToken: accessToken, accountIds: accountIds));
        close(strings.createdEarlier);
        return;
      }
      // Nothing was booked this time, which says nothing about the time before
      const undecided = {401, 429};
      final isRefused =
          !e.wasNeverSent && !e.mayHaveSucceeded && !undecided.contains(e.statusCode);
      final isUndecided = !isRefused && unanswered != null;
      if (!isUndecided) await _store.clear();
      if (e.errorCode == TransferService.rateUnavailable && mounted) {
        setState(() => _rate = const _MissingRate());
      }
      final mayExist = isUndecided && e.wasNeverSent;
      _stopSaving(
        error: mayExist ? strings.maybeCreated : _failure(e, strings),
        unanswered: isUndecided ? unanswered : null,
      );
    } on UnconfirmedWriteException {
      _stopSaving(error: strings.maybeCreated, unanswered: fields);
      if (!mounted) messenger.showSnackBar(SnackBar(content: Text(strings.leaveUnconfirmed)));
      await publisher.publishUnanswered(accessToken: accessToken);
    }
  }

  String _failure(ForkApiException error, TransferStrings strings) {
    if (TransferService.isGone(error)) return strings.accountGone;
    if (error.errorCode == TransferService.rateUnavailable) return strings.rateMissing;
    return transferFailure(error, strings, fallback: strings.createFailed);
  }

  void _stopSaving({required String error, required Map<String, Object?>? unanswered}) {
    if (!mounted) return;
    setState(() {
      _isSaving = false;
      _saveError = error;
      _unanswered = unanswered;
    });
  }

  Future<void> _confirmLeaving() async {
    final strings = TransferStrings.of(context);
    final navigator = Navigator.of(context);
    final isUnconfirmed = _unanswered != null;
    final leaves = await _ask(
      title: isUnconfirmed ? strings.leaveUnconfirmedQuestion : strings.discardQuestion,
      explanation: isUnconfirmed ? strings.leaveUnconfirmed : null,
      confirm: isUnconfirmed ? strings.leave : strings.discard,
    );
    if (leaves && mounted) navigator.pop();
  }

  Future<bool> _ask({
    required String title,
    required String? explanation,
    required String confirm,
  }) async {
    final strings = TransferStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: explanation == null ? null : Text(explanation),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(strings.keepEditing),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirm),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) {
    final strings = TransferStrings.of(context);
    final accounts = context.watch<AccountsProvider>().accounts;

    return PopScope(
      canPop: !_hasEntries && !_isSaving && _unanswered == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_isSaving) _confirmLeaving();
      },
      child: Scaffold(
        appBar: AppBar(title: SyncStatusTitle(title: strings.newTransfer)),
        body: SafeArea(
          child: _body(accounts, strings),
        ),
      ),
    );
  }

  Widget _body(List<Account> accounts, TransferStrings strings) {
    if (_isRestoring) return const Center(child: CircularProgressIndicator());
    if (accounts.length >= 2 || _unanswered != null) return _form(accounts, strings);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(strings.needsTwoAccounts, textAlign: TextAlign.center),
      ),
    );
  }

  Widget _form(List<Account> accounts, TransferStrings strings) {
    final isOffline = context.watch<ConnectivityService>().isOffline;
    final isLocked = _isSaving || _unanswered != null;
    final to = _to;

    return FormBody(
      saveBar: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_unanswered != null && !_isSaving)
            TextButton(onPressed: _startOver, child: Text(strings.discardUnfinished)),
          RecurringSaveBar(
            error: _saveError ?? _standingNotice(strings, isOffline: isOffline),
            isSaving: _isSaving,
            onSave: _save,
          ),
        ],
      ),
      child: ExcludeFocus(
        excluding: isLocked,
        child: AbsorbPointer(
          absorbing: isLocked,
          child: Opacity(
            opacity: isLocked ? 0.6 : 1,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                _accountInputs(accounts, strings),
                if (to != null) RecurringHint(_kindHint(to, strings)),
                TransferAmountField(
                  key: _amountKey,
                  controller: _amount,
                  label: strings.amount,
                  currency: _from?.currency,
                  error: _showsFieldErrors ? _amountError(_amount, _from, strings) : null,
                ),
                if (_hasTwoCurrencies)
                  TransferAmountField(
                    key: _receivedKey,
                    controller: _received,
                    label: strings.receivedAmount,
                    currency: to?.currency,
                    hint: _rateHint(strings),
                    error: _showsFieldErrors ? _receivedError(strings) : null,
                  ),
                RecurringDateField(label: strings.date, date: _date, onPicked: _setDate),
                TextField(
                  controller: _notes,
                  textCapitalization: TextCapitalization.sentences,
                  minLines: 1,
                  maxLines: 5,
                  decoration: InputDecoration(labelText: strings.notes),
                ),
                TransferTagsField(
                  selectedIds: _tagIds,
                  onPicked: (ids) => setState(() => _tagIds = ids),
                ),
                _feeInputs(strings),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String? _standingNotice(TransferStrings strings, {required bool isOffline}) {
    if (_unanswered != null) return strings.unfinished;
    return isOffline ? strings.offlineCreate : null;
  }

  Widget _accountInputs(List<Account> accounts, TransferStrings strings) {
    Widget select(
      GlobalKey key,
      String label,
      String? selectedId,
      ValueChanged<String?> onSelected,
    ) {
      return RecurringSelect<String?>(
        key: key,
        label: label,
        selected: _accountWith(selectedId)?.id,
        options: {
          if (_accountWith(selectedId) == null) null: strings.chooseAccount,
          for (final account in accounts) account.id: account.name,
        },
        onSelected: onSelected,
        error: _showsFieldErrors ? _accountError(_accountWith(selectedId), strings) : null,
      );
    }

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              // Picking the other side's account means the other direction
              select(
                _fromKey,
                strings.from,
                _fromId,
                (id) => _setAccounts(fromId: id, toId: id == _toId ? _fromId : _toId),
              ),
              select(
                _toKey,
                strings.to,
                _toId,
                (id) => _setAccounts(fromId: id == _fromId ? _toId : _fromId, toId: id),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: strings.swapAccounts,
          icon: const Icon(Icons.swap_vert),
          onPressed: () => _setAccounts(fromId: _toId, toId: _fromId),
        ),
      ],
    );
  }

  /// What the server makes of the transfer, see Transfer.kind_for_account.
  String _kindHint(Account to, TransferStrings strings) {
    const investments = {'investment', 'crypto'};
    if (to.accountType == 'loan') return strings.loanPaymentHint;
    if (to.accountType == 'credit_card') return strings.cardPaymentHint;
    if (investments.contains(to.accountType)) {
      final isReinvested = investments.contains(_from?.accountType);
      return isReinvested ? strings.plainTransferHint : strings.investmentHint;
    }
    return to.isLiability ? strings.cardPaymentHint : strings.plainTransferHint;
  }

  String _rateHint(TransferStrings strings) {
    return switch (_rate) {
      _NoRate() => strings.rateOfTheDay,
      _LoadingRate() => strings.rateLoading,
      _MissingRate() => strings.rateMissing,
      _KnownRate(:final rate) => _knownRateHint(rate, strings),
    };
  }

  String _knownRateHint(String rate, TransferStrings strings) {
    final from = _from?.currency ?? '';
    final to = _to?.currency ?? '';
    final amount = canonicalTransferAmount(_amount.text, from);
    final converted = amount == null || isZeroAmount(amount)
        ? null
        : MoneyMasker.mask(
            formatConvertedAmount(amount, rate, to),
            hidden: context.watch<PrivacyProvider>().hidden,
          );
    return strings.rateKnown('1 $from = ${formatExchangeRate(rate)} $to', converted);
  }

  Widget _feeInputs(TransferStrings strings) {
    return FormExtras(
      title: strings.bankCharges,
      children: [
        TransferAmountField(
          key: _sourceFeeKey,
          controller: _sourceFee,
          label: strings.outgoingFee,
          currency: _from?.currency,
          hint: strings.outgoingFeeHint,
          error: _showsFieldErrors ? _feeError(_sourceFee, _from, strings) : null,
        ),
        const SizedBox(height: 16),
        TransferAmountField(
          key: _destinationFeeKey,
          controller: _destinationFee,
          label: strings.incomingFee,
          currency: _to?.currency,
          hint: strings.incomingFeeHint,
          error: _showsFieldErrors ? _feeError(_destinationFee, _to, strings) : null,
        ),
      ],
    );
  }
}
