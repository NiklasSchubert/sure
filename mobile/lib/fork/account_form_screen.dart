import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'account_change_publisher.dart';
import 'account_entry_form.dart';
import 'account_form_draft.dart';
import 'account_form_fields.dart';
import 'account_manage_service.dart';
import 'account_recalculation.dart';
import 'decimal_text.dart';
import 'form_page.dart';
import 'loan_rate_changes_section.dart';
import 'managed_account.dart';
import 'minor_units.dart';
import 'recurring_form_fields.dart';
import 'strings/managed_account_strings.dart';
import 'unsaved_edits_guard.dart';

/// Adds an account of [accountType], or edits [account].
class AccountFormScreen extends StatefulWidget {
  final String accountType;
  final ManagedAccount? account;
  final AccountFormOptions options;
  final AccountManageService service;
  final AccountRecalculations recalculations;
  final AccountChangePublisher publisher;

  /// Called once a new account exists, also after the user left.
  final VoidCallback? onCreated;

  const AccountFormScreen({
    super.key,
    required this.accountType,
    this.account,
    required this.options,
    required this.service,
    required this.recalculations,
    required this.publisher,
    this.onCreated,
  });

  @override
  State<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends State<AccountFormScreen> with AccountEntryForm {
  final _formKey = GlobalKey<FormState>();
  final _today = DateUtils.dateOnly(DateTime.now());

  ManagedAccount? get _account => widget.account;

  late final _name = TextEditingController(text: _account?.account.name);
  late final _balance = TextEditingController(text: _initialBalance);
  late final _institutionName = TextEditingController(text: _account?.account.institutionName);
  late final _institutionDomain = TextEditingController(text: _account?.account.institutionDomain);
  late final _notes = TextEditingController(text: _account?.notes);
  late String _currency = _initialCurrency;
  late DateTime _openingDate = _initialOpeningDate;
  late bool _isExcluded = _account?.isExcludedFromReports ?? false;
  late bool? _usesCategoryMatcher = _account?.usesCategoryMatcher;
  late String? _costBasisMethod = _account?.costBasisMethod;
  late bool? _treatsBalanceAsCredit = _account?.cardSettings?.treatsBalanceAsAvailableCredit;
  late String? _balanceSign = _account?.cardSettings?.balanceSign;
  AccountTypeDraft? _typeDraft;

  bool get _isNew => _account == null;
  bool get _isDraft => _account?.isDraft ?? false;
  bool get _hasOpeningDate => _isNew || _isDraft;
  bool get _isLinked => _account?.isLinked ?? false;
  bool get _isProperty => widget.accountType == 'property';

  String get _initialCurrency => _account?.account.currency ?? widget.options.defaultCurrency;

  DateTime get _initialOpeningDate {
    if (!_isProperty) return widget.options.defaultOpeningDate;
    // Known for a property whose setup is not finished
    return DateTime.tryParse('${_account?.typeDetails['purchase_date']}') ?? _today;
  }

  String get _initialBalance {
    final account = _account;
    final hasNoBalance = account == null || account.isDraft;
    return hasNoBalance ? '' : decimalInput(account.balance);
  }

  List<TextEditingController> get _ownControllers =>
      [_name, _balance, _institutionName, _institutionDomain, _notes];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Needs the texts for the names of the fields
    _typeDraft ??= AccountTypeDraft(
      account: _account,
      fields: fieldsOfType(
        widget.accountType,
        options: widget.options,
        strings: ManagedAccountStrings.of(context),
        account: _account,
        today: _today,
      ),
    );
  }

  @override
  void dispose() {
    for (final controller in _ownControllers) {
      controller.dispose();
    }
    _typeDraft?.dispose();
    super.dispose();
  }

  Map<String, dynamic> _cardChanges() {
    final settings = _account?.cardSettings;
    return {
      if (_treatsBalanceAsCredit != settings?.treatsBalanceAsAvailableCredit)
        'treat_balance_as_available_credit': _treatsBalanceAsCredit,
      if (_balanceSign != settings?.balanceSign) 'balance_sign_override': _balanceSign ?? '',
    };
  }

  Map<String, dynamic> _changesTo(ManagedAccount account, AccountTypeDraft typeDraft) {
    final name = _name.text.trim();
    final institutionName = _institutionName.text.trim();
    final institutionDomain = _institutionDomain.text.trim();
    final notes = _notes.text.trim();
    final cardChanges = _cardChanges();
    final isBalanceChanged = _balance.text.trim() != _initialBalance;
    final isOpeningDateChanged = _openingDate != _initialOpeningDate;
    return {
      if (name != account.account.name) 'name': name,
      if (isBalanceChanged) 'balance': parseDecimalInput(_balance.text),
      if (_isDraft && (isBalanceChanged || isOpeningDateChanged))
        'opening_balance_date': isoDate(_openingDate),
      if (_currency != _initialCurrency) 'currency': _currency,
      if (institutionName != (account.account.institutionName ?? ''))
        'institution_name': institutionName,
      if (institutionDomain != (account.account.institutionDomain ?? ''))
        'institution_domain': institutionDomain,
      if (notes != account.notes) 'notes': notes,
      if (_isExcluded != account.isExcludedFromReports) 'exclude_from_reports': _isExcluded,
      if (_usesCategoryMatcher != account.usesCategoryMatcher)
        'enable_category_matcher': _usesCategoryMatcher,
      if (_costBasisMethod != account.costBasisMethod) 'cost_basis_method': _costBasisMethod,
      ...typeDraft.toUpdate(),
      if (cardChanges.isNotEmpty) 'card_settings': cardChanges,
    };
  }

  Map<String, dynamic> _newFields(AccountTypeDraft typeDraft) {
    final optional = {
      'institution_name': _institutionName.text.trim(),
      'institution_domain': _institutionDomain.text.trim(),
      'notes': _notes.text.trim(),
    };
    return {
      'account_type': widget.accountType,
      'name': _name.text.trim(),
      'balance': parseDecimalInput(_balance.text),
      'currency': _currency,
      'opening_balance_date': isoDate(_openingDate),
      for (final MapEntry(key: name, value: text) in optional.entries)
        if (text.isNotEmpty) name: text,
      if (_isExcluded) 'exclude_from_reports': true,
      ...typeDraft.toCreate(),
    };
  }

  bool _hasUnsavedEdits(AccountTypeDraft typeDraft) {
    if (isBusy) return false;
    final account = _account;
    if (account != null) return _changesTo(account, typeDraft).isNotEmpty;
    return typeDraft.isChanged ||
        _ownControllers.any((controller) => controller.text.trim().isNotEmpty) ||
        _currency != _initialCurrency ||
        _openingDate != _initialOpeningDate ||
        _isExcluded;
  }

  Future<void> _save(AccountTypeDraft typeDraft) async {
    if (isBusy) return;
    if (!validateInView(_formKey)) return;

    final account = _account;
    if (account == null) return _create(_newFields(typeDraft));

    final changes = _changesTo(account, typeDraft);
    if (changes.isEmpty) return Navigator.of(context).pop();
    await _update(account, changes);
  }

  void _publish(String accessToken) => unawaited(widget.publisher.publish(accessToken: accessToken));

  Future<void> _create(Map<String, dynamic> fields) {
    final strings = ManagedAccountStrings.of(context);
    return submit(
      strings,
      action: EntryAction.save,
      onUncertain: _publish,
      (accessToken) async {
        final created = await widget.service.create(accessToken: accessToken, fields: fields);
        unawaited(
          widget.publisher.publishCreation(accessToken: accessToken, accountId: created.id),
        );
        widget.onCreated?.call();
        return strings.created(created.account.name);
      },
    );
  }

  Future<void> _update(ManagedAccount account, Map<String, dynamic> changes) {
    final strings = ManagedAccountStrings.of(context);
    return submit(
      strings,
      action: EntryAction.save,
      onUncertain: _publish,
      (accessToken) async {
        Future<ManagedAccount> update() => widget.service.update(
              accessToken: accessToken,
              id: account.id,
              changes: changes,
            );
        final ManagedAccount updated;
        if (account.isActive) {
          updated = await widget.recalculations.write(
            accessToken: accessToken,
            accountIds: {account.id},
            request: update,
          );
        } else {
          // Its balance is not shown, so there is nothing to follow
          updated = await update();
        }
        _publish(accessToken);
        return updated.warning ?? strings.changesSaved;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final typeDraft = _typeDraft;
    if (typeDraft == null) return const SizedBox.shrink();
    return UnsavedEditsGuard(
      entries: [..._ownControllers, ...typeDraft.listenables],
      hasUnsavedEdits: () => _hasUnsavedEdits(typeDraft),
      child: _buildForm(typeDraft),
    );
  }

  Widget _buildForm(AccountTypeDraft typeDraft) {
    final strings = ManagedAccountStrings.of(context);
    final typeLabel = widget.options.typeOf(widget.accountType).label;
    return Form(
      key: _formKey,
      child: FormPage(
        title: _isNew ? typeLabel : strings.editAccount,
        isLocked: isBusy,
        saveBar: EntrySaveBar(form: this, onSave: () => _save(typeDraft)),
        children: [
          TextFormField(
            controller: _name,
            decoration: InputDecoration(labelText: strings.name),
            textCapitalization: TextCapitalization.sentences,
            validator: (name) => (name ?? '').trim().isEmpty ? strings.nameMissing : null,
          ),
          _gap,
          ..._isLinked
              ? [RecurringHint(strings.linkedBalance), _gap]
              : _buildBalance(strings),
          for (final field in typeDraft.fields) ..._buildField(typeDraft, field, strings),
          ..._buildSettings(strings),
          if (_isProperty)
            _buildNotes(strings)
          else
            FormExtras(
              title: strings.additionalDetails,
              children: [
                TextFormField(
                  controller: _institutionName,
                  decoration: InputDecoration(labelText: strings.institutionName),
                  textCapitalization: TextCapitalization.words,
                ),
                _gap,
                TextFormField(
                  controller: _institutionDomain,
                  decoration: InputDecoration(
                    labelText: strings.institutionDomain,
                    helperText: strings.institutionDomainHint,
                    helperMaxLines: 3,
                  ),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                ),
                _gap,
                _buildNotes(strings),
                _buildSwitch(
                  strings.excludeFromReports,
                  isOn: _isExcluded,
                  onChanged: (isOn) => setState(() => _isExcluded = isOn),
                ),
              ],
            ),
        ],
      ),
    );
  }

  static const _gap = SizedBox(height: SureSpacing.xl);

  String _balanceLabel(ManagedAccountStrings strings) {
    if (_isProperty) return _hasOpeningDate ? strings.purchasePrice : strings.marketValue;
    // The first balance of these two is the original one below
    final hasOriginalBalance = const {'loan', 'vehicle'}.contains(widget.accountType);
    return _isNew && !hasOriginalBalance ? strings.openingBalance : strings.balance;
  }

  List<Widget> _buildBalance(ManagedAccountStrings strings) {
    // The server keeps the date only together with a value
    final isRequired = !_isDraft || _openingDate != _initialOpeningDate;
    return [
      DecimalField(
        controller: _balance,
        label: _balanceLabel(strings),
        suffix: _currency,
        mayBeNegative: true,
        validator: (text) {
          final isUntouched = !_isNew && !_isDraft && text == _initialBalance;
          if (isUntouched) return null;
          if ((text ?? '').trim().isEmpty) return isRequired ? strings.balanceMissing : null;
          return decimalProblem(
            text ?? '',
            strings,
            decimals: storedDecimalsOf(_currency),
            digits: maxStoredWholeDigits,
            mayBeNegative: true,
          );
        },
      ),
      RecurringSelect<String>(
        label: strings.currency,
        selected: _currency,
        options: {
          _initialCurrency: _initialCurrency,
          for (final MapEntry(key: code, value: name) in widget.options.currencies.entries)
            code: '$code · $name',
        },
        onSelected: (currency) => setState(() => _currency = currency),
      ),
      _gap,
      if (_hasOpeningDate) ...[
        RecurringDateField(
          label: _isProperty ? strings.purchaseDate : strings.openingDate,
          date: _openingDate,
          firstDate: widget.options.earliestDate,
          lastDate: _today,
          onPicked: (date) => setState(() => _openingDate = date),
        ),
        _gap,
      ],
    ];
  }

  Widget _buildNotes(ManagedAccountStrings strings) => TextFormField(
        controller: _notes,
        minLines: 2,
        maxLines: 6,
        decoration: InputDecoration(labelText: strings.notes, helperText: strings.notesHint),
      );

  /// What the web only offers for an existing account.
  List<Widget> _buildSettings(ManagedAccountStrings strings) {
    final usesCategoryMatcher = _usesCategoryMatcher;
    final costBasisMethod = _costBasisMethod;
    final treatsBalanceAsCredit = _treatsBalanceAsCredit;
    return [
      if (treatsBalanceAsCredit != null)
        _buildSwitch(
          strings.balanceIsCredit,
          hint: strings.balanceIsCreditHint,
          isOn: treatsBalanceAsCredit,
          onChanged: (isOn) => setState(() => _treatsBalanceAsCredit = isOn),
        ),
      if (_account?.cardSettings?.hasBalanceSign ?? false) ...[
        RecurringSelect<String?>(
          label: strings.balanceSign,
          selected: _balanceSign,
          options: {
            null: strings.balanceSignAuto,
            'debt': strings.balanceSignDebt,
            'credit': strings.balanceSignCredit,
          },
          onSelected: (sign) => setState(() => _balanceSign = sign),
        ),
        RecurringHint(strings.balanceSignHint),
        _gap,
      ],
      if (usesCategoryMatcher != null)
        _buildSwitch(
          strings.categoryMatcher,
          hint: strings.categoryMatcherHint,
          isOn: usesCategoryMatcher,
          onChanged: (isOn) => setState(() => _usesCategoryMatcher = isOn),
        ),
      if (costBasisMethod != null) ...[
        RecurringSelect<String>(
          label: strings.costBasisMethod,
          selected: costBasisMethod,
          options: widget.options.costBasisMethods,
          onSelected: (method) => setState(() => _costBasisMethod = method),
        ),
        RecurringHint(strings.costBasisMethodHint),
        _gap,
      ],
    ];
  }

  Widget _buildSwitch(
    String title, {
    String? hint,
    required bool isOn,
    required ValueChanged<bool> onChanged,
  }) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: hint == null ? null : Text(hint),
        value: isOn,
        onChanged: onChanged,
      );

  List<Widget> _buildField(
    AccountTypeDraft typeDraft,
    AccountField field,
    ManagedAccountStrings strings,
  ) {
    void pick(Object? picked) => setState(() => typeDraft.pick(field, picked));
    final hint = field.hint;
    final hintBelow = [
      if (hint != null) ...[const SizedBox(height: SureSpacing.xs), RecurringHint(hint)],
      _gap,
    ];
    return switch (field) {
      AccountTextField() => [
          TextFormField(
            controller: typeDraft.controllerOf(field),
            decoration: InputDecoration(labelText: field.label),
            textCapitalization: TextCapitalization.words,
          ),
          _gap,
        ],
      // Brings its own gap
      AccountNumberField() => [
          DecimalField(
            controller: typeDraft.controllerOf(field),
            label: field.label,
            suffix: field.isAmount ? _currency : (field.isPercentage ? '%' : null),
            validator: (text) => _numberProblem(typeDraft, field, text ?? '', strings),
          ),
        ],
      AccountDateField() => [
          RecurringDateField(
            label: field.label,
            date: typeDraft.pickedOf(field) as DateTime?,
            firstDate: field.earliest,
            lastDate: field.latest,
            onPicked: pick,
            onCleared: field.isRequired ? null : () => pick(null),
          ),
          ...hintBelow,
        ],
      AccountChoiceField() => [
          _buildChoice(typeDraft, field, strings, onSelected: pick),
          ...hintBelow,
        ],
      AccountSwitchField() => [
          _buildSwitch(
            field.label,
            hint: hint,
            isOn: typeDraft.pickedOf(field) == true,
            onChanged: pick,
          ),
        ],
      LoanRateChangesField() => [
          if (typeDraft.hasVariableRate)
            LoanRateChangesSection(
              rateChanges: typeDraft.rateChanges,
              onChanged: () => setState(() {}),
            ),
        ],
    };
  }

  Widget _buildChoice(
    AccountTypeDraft typeDraft,
    AccountChoiceField field,
    ManagedAccountStrings strings, {
    required ValueChanged<String?> onSelected,
  }) {
    final picked = typeDraft.pickedOf(field) as String?;
    final noneLabel = field.noneLabel;
    final isKnown = picked == null || field.choices.containsKey(picked);
    return FormField<String?>(
      validator: (_) {
        final isMissing = field.isRequired && typeDraft.pickedOf(field) == null;
        return isMissing ? strings.required : null;
      },
      builder: (state) => RecurringSelect<String?>(
        label: field.label,
        selected: picked,
        options: {
          if (noneLabel != null || picked == null) null: noneLabel ?? '',
          ...field.choices,
          // From a bank connection
          if (!isKnown) picked: picked,
        },
        error: state.errorText,
        onSelected: (choice) {
          onSelected(choice);
          if (state.hasError) state.validate();
        },
      ),
    );
  }

  String? _numberProblem(
    AccountTypeDraft typeDraft,
    AccountNumberField field,
    String text,
    ManagedAccountStrings strings,
  ) {
    if (text.trim().isEmpty) {
      final mayBeEmpty = !field.isRequired || !_isNew;
      return mayBeEmpty ? null : strings.required;
    }
    if (typeDraft.isUntouched(field)) return null;

    final currencyDecimals = storedDecimalsOf(_currency);
    final isLimited = field.isAmount && currencyDecimals < field.decimals;
    final problem = decimalProblem(
      text,
      strings,
      decimals: isLimited ? currencyDecimals : field.decimals,
      digits: field.digits,
    );
    if (problem != null) return problem;

    final least = field.least;
    if (least == null) return null;
    final number = int.parse(parseDecimalInput(text) ?? '0');
    final most = field.most;
    if (most == null) return number < least ? strings.atLeast(least) : null;
    final isInRange = number >= least && number <= most;
    return isInRange ? null : strings.between(least, most);
  }
}
