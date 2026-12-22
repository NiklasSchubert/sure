import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/category.dart' as models;
import '../providers/accounts_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/privacy_provider.dart';
import '../utils/amount_parser.dart';
import 'api/fork_api_client.dart';
import 'category_cache.dart';
import 'category_picker_sheet.dart';
import 'device_locale.dart';
import 'recurring_changes.dart';
import 'recurring_form_fields.dart';
import 'recurring_schedule.dart';
import 'recurring_service.dart';
import 'strings/recurring_strings.dart';
import 'sync_status.dart';

const _editableKinds = ['bill', 'subscription', 'installment', 'other'];

const _maxInterval = 99;
const _minInstallments = 2;
const _maxInstallments = 600;

/// Creates a bill or income, or edits the series with [seriesId].
class RecurringFormScreen extends StatefulWidget {
  final String? seriesId;
  final bool isIncome;

  /// Gets the series as the server answered it, before the form closes.
  final ValueChanged<Map<String, dynamic>> onSaved;

  /// Called when a save may have succeeded although its answer got lost.
  final VoidCallback onMaybeSaved;
  final RecurringService? service;
  final Future<String?> Function()? accessTokenLoader;
  final DateTime Function() clock;

  const RecurringFormScreen.create({
    super.key,
    required this.isIncome,
    required this.onSaved,
    required this.onMaybeSaved,
    this.service,
    this.accessTokenLoader,
    this.clock = DateTime.now,
  }) : seriesId = null;

  const RecurringFormScreen.edit({
    super.key,
    required String this.seriesId,
    required this.onSaved,
    required this.onMaybeSaved,
    this.isIncome = false,
    this.service,
    this.accessTokenLoader,
    this.clock = DateTime.now,
  });

  @override
  State<RecurringFormScreen> createState() => _RecurringFormScreenState();
}

class _RecurringFormScreenState extends State<RecurringFormScreen> {
  late final RecurringService _service = widget.service ?? RecurringService();

  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _interval = TextEditingController(text: '2');
  final _installments = TextEditingController();
  final _paymentUrl = TextEditingController();
  final _bankReference = TextEditingController();
  final _notes = TextEditingController();
  final _amountFocus = FocusNode();

  late bool _isIncome = widget.isIncome;
  late DateTime _firstDueOn = DateUtils.dateOnly(widget.clock());
  late RecurringSchedule _schedule = RecurringSchedule(
    widget.isIncome ? FrequencyPreset.biweekly : FrequencyPreset.monthly,
  ).withDefaultsFrom(_firstDueOn);
  bool _hadCustomSchedule = false;
  String? _currency;
  bool _hasChosenCurrency = false;
  String? _accountId;
  String? _accountName;
  String _billType = 'bill';
  String? _categoryId;
  DateTime? _renewsOn;
  DateTime? _trialEndsOn;
  DateTime? _cancelledOn;
  bool _autopay = false;
  bool _referenceOnly = false;

  late String? _seriesId = widget.seriesId;

  // Null when a lost answer leaves open what the server has
  Map<String, Object?>? _initialFields;
  Map<String, Object?>? _unansweredCreate;
  bool _isLoading = false;
  bool _isSaving = false;
  bool _showsFieldErrors = false;
  String? _loadError;
  String? _saveError;

  bool get _isNew => _seriesId == null;

  // Transfers have neither a kind to pick nor a category
  bool get _hasKind => !_isNew && _editableKinds.contains(_billType);
  bool get _takesCategory => !_isIncome && _editableKinds.contains(_billType);

  List<TextEditingController> get _controllers =>
      [_name, _amount, _interval, _installments, _paymentUrl, _bankReference, _notes];

  @override
  void initState() {
    super.initState();
    if (_isNew) {
      _currency = _defaultCurrency();
      _initialFields = _fields();
    } else {
      _isLoading = true;
    }
    for (final controller in _controllers) {
      controller.addListener(_onEdited);
    }
    _amountFocus.addListener(_onEdited);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    _amountFocus.dispose();
    super.dispose();
  }

  void _onEdited() => setState(() {});

  String? _defaultCurrency() {
    final accounts = context.read<AccountsProvider>();
    return accounts.familyCurrency ?? accounts.accounts.firstOrNull?.currency;
  }

  Future<String?> _accessToken() {
    final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    return loader();
  }

  Future<void> _load() async {
    final strings = RecurringStrings.of(context);
    final categories = context.read<CategoriesProvider>();
    final token = await _accessToken();
    if (!mounted) return;
    if (token == null) {
      _showLoadError(strings.signInAgain);
      return;
    }

    categories.fetchCategories(accessToken: token);
    final id = _seriesId;
    if (id == null) return;

    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final bill = await _service.fetchBill(accessToken: token, id: id);
      if (!mounted) return;
      _fill(bill);
      setState(() => _isLoading = false);
    } on ForkApiException catch (e) {
      if (mounted) _showLoadError(_failureText(e, strings, fallback: strings.billLoadFailed));
    }
  }

  // Creating needs nothing from the server up front, so only saving can fail
  void _showLoadError(String message) {
    if (_isNew) return;
    setState(() {
      _isLoading = false;
      _loadError = message;
    });
  }

  void _fill(Map<String, dynamic> bill) {
    _seriesId = bill['id']?.toString();
    final account = bill['account'];
    final dueOn = _parseDate(bill['next_due_date']) ?? DateUtils.dateOnly(widget.clock());
    final schedule = RecurringSchedule.fromBill(bill);

    _billType = bill['bill_type']?.toString() ?? 'bill';
    _isIncome = _billType == 'income';
    _currency = bill['currency']?.toString();
    _accountId = account is Map ? account['id']?.toString() : null;
    _accountName = account is Map ? account['name']?.toString() : null;
    _categoryId = bill['category_id']?.toString();
    _renewsOn = _parseDate(bill['renews_on']);
    _trialEndsOn = _parseDate(bill['trial_ends_on']);
    _cancelledOn = _parseDate(bill['cancelled_on']);
    _autopay = bill['autopay'] == true;
    _referenceOnly = bill['reference_only'] == true;
    _hadCustomSchedule = schedule.preset == FrequencyPreset.custom;
    _schedule = schedule.withDefaultsFrom(dueOn);

    _name.text = bill['display_name']?.toString() ?? '';
    _amount.text = _amountText(bill['amount_decimal']?.toString() ?? '');
    _interval.text = '${_schedule.interval}';
    _installments.text = bill['end_after_count']?.toString() ?? '';
    _paymentUrl.text = bill['payment_url']?.toString() ?? '';
    _bankReference.text = bill['bank_reference']?.toString() ?? '';
    _notes.text = bill['notes']?.toString() ?? '';
    _initialFields = _fields();
  }

  /// Everything the visible part of the form holds, as the API names it.
  Map<String, Object?> _fields() {
    return {
      'name': _name.text.trim(),
      'amount': _canonicalAmount() ?? _amount.text,
      'account_id': _accountId,
      if (_isNew) ...{
        'currency': _currency,
        'first_due_on': _apiDate(_firstDueOn),
        'is_income': _isIncome,
      },
      ..._scheduleFields(),
      if (_hasKind) 'bill_type': _billType,
      if (_takesCategory) 'category_id': _categoryId,
      if (_hasKind && _billType == 'installment') 'end_after_count': _number(_installments),
      if (_hasKind && _billType == 'subscription') ...{
        'renews_on': _apiDate(_renewsOn),
        'trial_ends_on': _apiDate(_trialEndsOn),
        'cancelled_on': _apiDate(_cancelledOn),
      },
      if (!_isIncome) ...{
        'payment_url': _paymentUrl.text.trim(),
        'bank_reference': _bankReference.text.trim(),
        'reference_only': _referenceOnly,
        'autopay': _autopay,
      },
      'notes': _notes.text.trim(),
    };
  }

  Map<String, Object?> _scheduleFields() {
    final isInterval = _schedule.preset == FrequencyPreset.interval;
    return {
      'frequency_preset': _schedule.preset.name,
      if (isInterval) ...{
        'frequency_interval': _number(_interval),
        'frequency_interval_unit': _schedule.intervalUnit?.name,
      },
      // A new series takes the day from its first due date
      if (!_isNew) ...{
        if (_schedule.needsDayOfMonth) 'frequency_day_of_month': _schedule.dayOfMonth,
        if (_schedule.needsSecondDayOfMonth)
          'frequency_second_day_of_month': _schedule.secondDayOfMonth,
        if (_schedule.needsWeekday) 'frequency_weekday': _schedule.weekday,
        if (_schedule.needsMonthOfYear) 'frequency_month_of_year': _schedule.monthOfYear,
        if (_schedule.preset == FrequencyPreset.once)
          'frequency_once_on': _apiDate(_schedule.onceOn),
      },
    };
  }

  Map<String, Object?> _changes() {
    final current = _fields();
    final initial = _initialFields;
    if (initial == null) return current;
    if (!_isNew) return recurringChanges(initial: initial, current: current);
    return mapEquals(current, initial) ? const {} : current;
  }

  String? _canonicalAmount() {
    try {
      return AmountParser.canonicalize(_amount.text, locale: _amountLocale);
    } on FormatException {
      return null;
    }
  }

  String? _amountError(RecurringStrings strings) {
    final amount = _canonicalAmount();
    final isPositive = amount != null && !amount.startsWith('-') && amount != '0';
    return isPositive ? null : strings.amountInvalid;
  }

  String? _intervalError(RecurringStrings strings) {
    if (_schedule.preset != FrequencyPreset.interval) return null;
    final isValid = _isBetween(_number(_interval), 1, _maxInterval);
    return isValid ? null : strings.numberBetween(1, _maxInterval);
  }

  String? _installmentsError(RecurringStrings strings) {
    final isPlan = _hasKind && _billType == 'installment';
    if (!isPlan || _installments.text.trim().isEmpty) return null;
    final isValid = _isBetween(_number(_installments), _minInstallments, _maxInstallments);
    return isValid ? null : strings.numberBetween(_minInstallments, _maxInstallments);
  }

  String? _nameError(RecurringStrings strings) =>
      _name.text.trim().isEmpty ? strings.nameMissing : null;

  bool _isValid(RecurringStrings strings) => [
        _nameError(strings),
        _amountError(strings),
        _intervalError(strings),
        _installmentsError(strings),
      ].every((error) => error == null);

  Future<void> _save() async {
    if (_isSaving) return;
    final strings = RecurringStrings.of(context);
    if (!_isValid(strings)) {
      setState(() {
        _showsFieldErrors = true;
        _saveError = strings.checkFields;
      });
      return;
    }

    final fields = _changes();
    if (fields.isEmpty) {
      Navigator.of(context).pop();
      return;
    }

    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    setState(() {
      _isSaving = true;
      _saveError = null;
    });
    final (saved, error) = await _send(fields, strings);
    if (saved != null) widget.onSaved(saved);
    if (!mounted) return;
    if (saved == null || error != null) {
      setState(() {
        _isSaving = false;
        _saveError = error;
      });
      return;
    }

    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  /// With both a saved bill and a message, the form stays open on that bill.
  Future<(Map<String, dynamic>? saved, String? error)> _send(
    Map<String, Object?> fields,
    RecurringStrings strings,
  ) async {
    final token = await _accessToken();
    if (token == null) return (null, strings.signInAgain);

    final unanswered = _unansweredCreate;
    if (unanswered != null) {
      final Map<String, dynamic>? created;
      try {
        created = await _service.findCreatedBill(accessToken: token, fields: unanswered);
      } on ForkApiException catch (e) {
        final fallback = RecurringService.mayHaveSucceeded(e)
            ? strings.billMaybeSaved
            : _failureText(e, strings, fallback: strings.billSaveFailed);
        return (null, fallback);
      }

      _unansweredCreate = null;
      if (created != null) {
        if (mapEquals(unanswered, fields)) return (created, null);
        if (mounted) _fill(created);
        return (created, strings.billWasSaved);
      }
    }

    final id = _seriesId;
    try {
      final saved = id == null
          ? await _service.createBill(accessToken: token, fields: fields)
          : await _service.updateBill(accessToken: token, id: id, fields: fields);
      return (saved, null);
    } on ForkApiException catch (e) {
      if (!RecurringService.mayHaveSucceeded(e)) {
        return (null, _failureText(e, strings, fallback: strings.billSaveFailed));
      }
      if (id == null) _unansweredCreate = fields;
      _initialFields = null;
      widget.onMaybeSaved();
      return (null, strings.billMaybeSaved);
    }
  }

  Future<void> _confirmDiscard() async {
    final strings = RecurringStrings.of(context);
    final navigator = Navigator.of(context);
    final discards = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.discardQuestion),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(strings.keepEditing),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(strings.discard),
          ),
        ],
      ),
    );
    if (discards == true && mounted) navigator.pop();
  }

  Future<void> _pickCategory(List<models.Category> categories) async {
    final picked = await showCategoryPicker(
      context,
      categories: categories,
      selectedCategoryId: _categoryId,
    );
    if (picked == null || !mounted) return;
    setState(() => _categoryId = picked.categoryId);
  }

  void _selectAccount(String? id) {
    final accounts = context.read<AccountsProvider>().accounts;
    final account = accounts.where((account) => account.id == id).firstOrNull;
    setState(() {
      _accountId = id;
      final followsAccount = _isNew && !_hasChosenCurrency && account != null;
      if (followsAccount) _currency = account.currency;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = RecurringStrings.of(context);
    final showsForm = !_isLoading && _loadError == null;
    final hasUnsavedChanges = showsForm && _changes().isNotEmpty;

    return PopScope(
      canPop: !hasUnsavedChanges && !_isSaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_isSaving) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(title: SyncStatusTitle(title: _title(strings))),
        body: SafeArea(child: _body(strings)),
      ),
    );
  }

  String _title(RecurringStrings strings) {
    if (_isNew) return _isIncome ? strings.newIncome : strings.newBill;
    return _isIncome ? strings.editIncome : strings.editBill;
  }

  Widget _body(RecurringStrings strings) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    final loadError = _loadError;
    if (loadError != null) return RecurringLoadError(message: loadError, onRetry: _load);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: AbsorbPointer(
              absorbing: _isSaving,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  ..._essentials(strings),
                  ..._scheduleInputs(strings),
                  if (_hasKind) ..._kindInputs(strings),
                  if (_takesCategory) _categoryInput(strings),
                  _moreOptions(strings),
                ],
              ),
            ),
          ),
        ),
        RecurringSaveBar(error: _saveError, isSaving: _isSaving, onSave: _save),
      ],
    );
  }

  List<Widget> _essentials(RecurringStrings strings) {
    final hidesAmount = context.watch<PrivacyProvider>().hidden && !_amountFocus.hasFocus;
    final accounts = context.watch<AccountsProvider>();
    final accountNames = {
      if (_accountId case final id?) id: _accountName ?? '',
      for (final account in accounts.accounts) account.id: account.name,
    };

    return [
      TextField(
        controller: _name,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: strings.name(isIncome: _isIncome),
          errorText: _showsFieldErrors ? _nameError(strings) : null,
        ),
      ),
      TextField(
        controller: _amount,
        focusNode: _amountFocus,
        obscureText: hidesAmount,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: strings.amount(isIncome: _isIncome),
          suffixText: _currency,
          helperText: _isNew ? null : strings.amountEditHint(isIncome: _isIncome),
          helperMaxLines: 3,
          errorText: _showsFieldErrors ? _amountError(strings) : null,
        ),
      ),
      if (_isNew) ...[
        RecurringSelect<String?>(
          label: strings.currency,
          selected: _currency,
          options: {
            for (final currency in _currencies(accounts)) currency: currency,
          },
          onSelected: (currency) => setState(() {
            _currency = currency;
            _hasChosenCurrency = true;
          }),
        ),
        RecurringDateField(
          label: strings.firstDueOn(isIncome: _isIncome),
          date: _firstDueOn,
          onPicked: (date) => setState(() => _firstDueOn = date),
        ),
      ],
      RecurringSelect<String?>(
        label: strings.account(isIncome: _isIncome),
        selected: _accountId,
        options: {null: strings.anyAccount, ...accountNames},
        onSelected: _selectAccount,
      ),
    ];
  }

  List<String> _currencies(AccountsProvider accounts) {
    final known = {
      if (_currency case final currency?) currency,
      if (accounts.familyCurrency case final currency?) currency,
      for (final account in accounts.accounts) account.currency,
    };
    return [...known, ...recurringCurrencies.where((currency) => !known.contains(currency))];
  }

  List<Widget> _scheduleInputs(RecurringStrings strings) {
    final presets = [
      for (final preset in FrequencyPreset.values)
        if (preset != FrequencyPreset.custom || _hadCustomSchedule) preset,
    ];
    final isInterval = _schedule.preset == FrequencyPreset.interval;
    final isOnce = _schedule.preset == FrequencyPreset.once;

    return [
      RecurringSelect<FrequencyPreset>(
        label: strings.frequency(isIncome: _isIncome),
        selected: _schedule.preset,
        options: {for (final preset in presets) preset: strings.presetName(preset)},
        onSelected: (preset) => _changeSchedule(_schedule.copyWith(preset: preset)),
      ),
      if (isInterval) _intervalInputs(strings),
      if (!_isNew) ..._scheduleDetails(strings),
      if (isOnce)
        RecurringHint(strings.onceHint)
      else if (_isNew)
        RecurringHint(strings.frequencyNewHint),
    ];
  }

  void _changeSchedule(RecurringSchedule schedule) => setState(() => _schedule = schedule);

  Widget _intervalInputs(RecurringStrings strings) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Expanded(
          child: TextField(
            controller: _interval,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: strings.repeatsEvery,
              errorText: _showsFieldErrors ? _intervalError(strings) : null,
              errorMaxLines: 2,
            ),
          ),
        ),
        Expanded(
          child: RecurringSelect<IntervalUnit>(
            label: strings.intervalUnit,
            selected: _schedule.intervalUnit ?? IntervalUnit.monthly,
            options: {for (final unit in IntervalUnit.values) unit: strings.unitName(unit)},
            onSelected: (unit) => _changeSchedule(_schedule.copyWith(intervalUnit: unit)),
          ),
        ),
      ],
    );
  }

  List<Widget> _scheduleDetails(RecurringStrings strings) {
    final days = {
      for (var day = 1; day <= 31; day++) day: strings.dayName(day),
      RecurringSchedule.lastDay: strings.dayName(RecurringSchedule.lastDay),
    };

    return [
      if (_schedule.needsDayOfMonth)
        RecurringSelect<int?>(
          label: strings.onDay,
          selected: _schedule.dayOfMonth,
          options: days,
          onSelected: (day) => _changeSchedule(_schedule.copyWith(dayOfMonth: day)),
        ),
      if (_schedule.needsSecondDayOfMonth)
        RecurringSelect<int?>(
          label: strings.andDay,
          selected: _schedule.secondDayOfMonth,
          options: days,
          onSelected: (day) => _changeSchedule(_schedule.copyWith(secondDayOfMonth: day)),
        ),
      if (_schedule.needsWeekday)
        RecurringSelect<int?>(
          label: strings.onWeekday,
          selected: _schedule.weekday,
          options: {for (var day = 0; day < 7; day++) day: strings.weekdayName(day)},
          onSelected: (weekday) => _changeSchedule(_schedule.copyWith(weekday: weekday)),
        ),
      if (_schedule.needsMonthOfYear)
        RecurringSelect<int?>(
          label: strings.inMonth,
          selected: _schedule.monthOfYear,
          options: {for (var month = 1; month <= 12; month++) month: strings.monthName(month)},
          onSelected: (month) => _changeSchedule(_schedule.copyWith(monthOfYear: month)),
        ),
      if (_schedule.preset == FrequencyPreset.once)
        RecurringDateField(
          label: strings.onceOn(isIncome: _isIncome),
          date: _schedule.onceOn,
          onPicked: (date) => _changeSchedule(_schedule.copyWith(onceOn: date)),
        ),
    ];
  }

  List<Widget> _kindInputs(RecurringStrings strings) {
    return [
      RecurringSelect<String>(
        label: strings.kind,
        selected: _billType,
        options: {for (final kind in _editableKinds) kind: strings.kindName(kind)},
        onSelected: (kind) => setState(() => _billType = kind),
      ),
      if (_billType == 'installment')
        TextField(
          controller: _installments,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: strings.installmentCount,
            helperText: strings.installmentCountHint,
            helperMaxLines: 3,
            errorText: _showsFieldErrors ? _installmentsError(strings) : null,
          ),
        ),
      if (_billType == 'subscription') ...[
        RecurringDateField(
          label: strings.renewsOn,
          date: _renewsOn,
          onPicked: (date) => setState(() => _renewsOn = date),
          onCleared: () => setState(() => _renewsOn = null),
        ),
        RecurringDateField(
          label: strings.trialEndsOn,
          date: _trialEndsOn,
          onPicked: (date) => setState(() => _trialEndsOn = date),
          onCleared: () => setState(() => _trialEndsOn = null),
        ),
        RecurringDateField(
          label: strings.cancelledOn,
          date: _cancelledOn,
          onPicked: (date) => setState(() => _cancelledOn = date),
          onCleared: () => setState(() => _cancelledOn = null),
        ),
        RecurringHint(strings.cancelledOnHint),
      ],
    ];
  }

  Widget _categoryInput(RecurringStrings strings) {
    final fetched = context.watch<CategoriesProvider>().categories;
    final categories = fetched.isNotEmpty ? fetched : CategoryCache.instance.categories;
    final selected = categories.where((category) => category.id == _categoryId).firstOrNull;
    final unknownName = _categoryId == null ? strings.noCategory : '…';

    return RecurringTapField(
      label: strings.category,
      text: selected?.displayName ?? unknownName,
      icon: Icons.arrow_drop_down,
      onTap: () => _pickCategory(categories),
    );
  }

  Widget _moreOptions(RecurringStrings strings) {
    return ExpansionTile(
      title: Text(strings.moreOptions),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.symmetric(vertical: 8),
      shape: const Border(),
      children: [
        if (!_isIncome) ...[
          TextField(
            controller: _paymentUrl,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: strings.paymentUrl,
              helperText: strings.paymentUrlHint,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _bankReference,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: strings.bankReference,
              helperText: strings.bankReferenceHint,
              helperMaxLines: 6,
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.referenceOnly),
            subtitle: Text(strings.referenceOnlyHint),
            value: _referenceOnly,
            onChanged: (isOn) => setState(() => _referenceOnly = isOn),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.paysAutomatically),
            subtitle: Text(strings.paysAutomaticallyHint),
            value: _autopay,
            onChanged: (isOn) => setState(() => _autopay = isOn),
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          controller: _notes,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: strings.notes),
        ),
      ],
    );
  }
}

String _failureText(
  ForkApiException error,
  RecurringStrings strings, {
  required String fallback,
}) {
  if (error.isNetworkError) return strings.noConnection;
  if (error.isUnauthorized) return strings.signInAgain;
  if (RecurringService.lacksBillEndpoint(error)) return strings.billsUnsupported;
  return switch (error.errorCode) {
    'record_not_found' => strings.billNotFound,
    'feature_disabled' => strings.previewFeaturesOff,
    'recurring_disabled' => strings.recurringSwitchedOff,
    'forbidden' => strings.billReadOnly,
    'validation_failed' => error.message ?? fallback,
    _ => fallback,
  };
}

String _decimalSeparator(String locale) =>
    NumberFormat.decimalPattern(locale).symbols.DECIMAL_SEP;

/// The amount parser drops separators other than these two, like the Persian
/// one, and would read 15.99 as 1599.
String get _amountLocale =>
    const {'.', ','}.contains(_decimalSeparator(deviceLocale)) ? deviceLocale : 'en';

/// The server's exact decimal in the way the phone writes numbers, without
/// going through a floating point number.
String _amountText(String decimal) {
  final unsigned = decimal.replaceFirst('-', '');
  if (unsigned.isEmpty) return '';

  final [whole, ...rest] = unsigned.split('.');
  final significant = (rest.firstOrNull ?? '').replaceFirst(RegExp(r'0+$'), '');
  if (significant.isEmpty) return whole;

  final separator = _decimalSeparator(_amountLocale);
  return '$whole$separator${significant.padRight(2, '0')}';
}

int? _number(TextEditingController controller) => int.tryParse(controller.text.trim());

bool _isBetween(int? number, int min, int max) => number != null && number >= min && number <= max;

String? _apiDate(DateTime? date) => date == null ? null : DateFormat('yyyy-MM-dd', 'en').format(date);

DateTime? _parseDate(Object? raw) => raw is String ? DateTime.tryParse(raw) : null;
