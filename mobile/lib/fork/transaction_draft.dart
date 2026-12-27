import 'package:flutter/material.dart';

import '../models/account.dart';
import '../models/category.dart' as models;
import 'calculator_input.dart';
import 'decimal_text.dart';
import 'transaction_label_fields.dart';

/// What a new transaction still needs before it can be saved.
enum DraftStep { category, amount }

/// What a new transaction starts with when it repeats another one. The date is
/// not part of it.
class TransactionTemplate {
  final String name;

  /// Unsigned, as a plain decimal. Null when it cannot be read.
  final String? amount;
  final String currency;
  final bool isIncome;
  final models.Category? category;
  final TransactionLabels labels;
  final String notes;

  const TransactionTemplate({
    required this.name,
    required this.amount,
    required this.currency,
    required this.isIncome,
    required this.category,
    required this.labels,
    required this.notes,
  });
}

/// A new transaction while it is entered, kept by its form.
class TransactionDraft extends ChangeNotifier {
  final Account _openedFor;
  final TransactionTemplate? _template;
  final _openedOn = DateTime.now();
  late final title = TextEditingController(text: _template?.name);
  late final notes = TextEditingController(text: _template?.notes);
  late final labels = ValueNotifier(_template?.labels ?? const TransactionLabels());

  /// Tells about every entry, also those in [title], [notes] and [labels].
  late final Listenable entries = Listenable.merge([this, title, notes, labels]);

  late Account _account = _openedFor;
  late DateTime _date = _openedOn;
  late bool _isIncome = _template?.isIncome ?? false;
  late models.Category? _category = _template?.category;
  late bool _isCategoryChosen = _template != null;
  late CalculatorInput _calculation = CalculatorInput.startingWithStored(_template?.amount);

  TransactionDraft(Account account, {TransactionTemplate? template})
      : _openedFor = account,
        _template = template;

  Account get account => _account;
  set account(Account account) {
    _account = account;
    notifyListeners();
  }

  /// That of the repeated transaction, which can differ from its account's, or
  /// else that of [account].
  String get currency {
    final isInOpenedAccount = _account.id == _openedFor.id;
    final repeated = isInOpenedAccount ? _template?.currency : null;
    return repeated ?? _account.currency;
  }

  DateTime get date => _date;
  set date(DateTime date) {
    _date = date;
    notifyListeners();
  }

  bool get isIncome => _isIncome;
  set isIncome(bool isIncome) {
    _isIncome = isIncome;
    notifyListeners();
  }

  String get nature => _isIncome ? 'income' : 'expense';

  models.Category? get category => _category;

  bool get isCategoryChosen => _isCategoryChosen;

  /// Null chooses to leave the transaction uncategorized.
  void chooseCategory(models.Category? category) {
    _category = category;
    _isCategoryChosen = true;
    notifyListeners();
  }

  CalculatorInput get calculation => _calculation;
  set calculation(CalculatorInput calculation) {
    _calculation = calculation;
    notifyListeners();
  }

  /// In [currency], as a plain decimal. Null until it is above
  /// zero.
  String? get amount {
    final amount = _calculation.outcomeIn(currency).amount;
    final isMissing = amount == null || isZeroDecimal(amount);
    return isMissing ? null : amount;
  }

  /// Null when everything needed is there.
  DraftStep? get missingStep {
    if (!_isCategoryChosen) return DraftStep.category;
    return amount == null ? DraftStep.amount : null;
  }

  bool get hasEntries =>
      title.text.trim().isNotEmpty ||
      notes.text.trim().isNotEmpty ||
      _category != null ||
      !_calculation.isEmpty ||
      labels.value.merchant != null ||
      labels.value.tagNamesById.isNotEmpty ||
      _account.id != _openedFor.id ||
      !DateUtils.isSameDay(_date, _openedOn);

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    labels.dispose();
    super.dispose();
  }
}
