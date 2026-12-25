import 'package:flutter/material.dart';

import '../models/account.dart';
import '../models/category.dart' as models;
import 'calculator_input.dart';
import 'decimal_text.dart';
import 'transaction_label_fields.dart';

/// What a new transaction still needs before it can be saved.
enum DraftStep { category, amount }

/// A new transaction while it is entered, kept by its form.
class TransactionDraft extends ChangeNotifier {
  final Account _openedFor;
  final _openedOn = DateTime.now();
  final title = TextEditingController();
  final labels = ValueNotifier(const TransactionLabels());

  /// Tells about every entry, also those in [title] and [labels].
  late final Listenable entries = Listenable.merge([this, title, labels]);

  late Account _account = _openedFor;
  late DateTime _date = _openedOn;
  bool _isIncome = false;
  models.Category? _category;
  bool _isCategoryChosen = false;
  CalculatorInput _calculation = CalculatorInput.empty;

  TransactionDraft(Account account) : _openedFor = account;

  Account get account => _account;
  set account(Account account) {
    _account = account;
    notifyListeners();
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

  /// In the currency of [account], as a plain decimal. Null until it is above
  /// zero.
  String? get amount {
    final amount = _calculation.outcomeIn(_account.currency).amount;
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
      _category != null ||
      !_calculation.isEmpty ||
      labels.value.merchant != null ||
      labels.value.tagNamesById.isNotEmpty ||
      _account.id != _openedFor.id ||
      !DateUtils.isSameDay(_date, _openedOn);

  @override
  void dispose() {
    title.dispose();
    labels.dispose();
    super.dispose();
  }
}
