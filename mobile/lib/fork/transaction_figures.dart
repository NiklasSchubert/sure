import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/offline_transaction.dart';
import '../models/transaction.dart';
import '../providers/transaction_splits_provider.dart';
import '../utils/amount_parser.dart';
import 'decimal_text.dart';
import 'transaction_meta_store.dart';

/// Why date, amount and type cannot all be changed, as in the web's drawer.
enum FigureLock {
  none,
  split,

  /// Cached before the app knew where transactions come from.
  unknownOrigin,
  fromBank,
  transfer,
  unconfirmedTransfer;

  bool get locksAmount => this != none;
  bool get locksDate => this == split || this == unknownOrigin || this == fromBank;
}

// Transaction::TRANSFER_KINDS
const transferKinds = {'funds_movement', 'cc_payment', 'loan_payment', 'investment_contribution'};

final _plainDecimal = RegExp(r'^-?\d+(\.\d+)?$');

/// The unsigned amount as a plain decimal, null when it cannot be read.
String? exactAmountOf(Transaction transaction) {
  final exact = transaction.amountDecimal ?? transaction.amount;
  try {
    // One created here keeps the plain number until the next sync, others
    // without an exact amount only have the text for display
    final isPlain = _plainDecimal.hasMatch(exact);
    final canonical = AmountParser.canonicalize(exact, locale: isPlain ? 'en' : null);
    return canonical.replaceFirst('-', '');
  } on FormatException {
    return null;
  }
}

/// The amount of [transaction] as text to show. One the app saved itself is a
/// plain number until the next sync.
String shownAmountOf(Transaction transaction) => _plainDecimal.hasMatch(transaction.amount)
    ? formatDecimalMoney(transaction.amount, transaction.currency)
    : inPhoneFormat(transaction.amount, transaction.currency);

/// Date, amount and type on the detail page of [transaction].
class TransactionFigures extends ChangeNotifier {
  final OfflineTransaction transaction;
  final TransactionSplitsProvider _splits;
  String _date;
  String _nature;
  String? _enteredAmount;

  TransactionFigures(this.transaction, {required TransactionSplitsProvider splits})
      : _splits = splits,
        _date = transaction.date,
        _nature = transaction.nature;

  factory TransactionFigures.of(BuildContext context, OfflineTransaction transaction) =>
      TransactionFigures(transaction, splits: context.read<TransactionSplitsProvider>());

  FigureLock get lock {
    final meta = TransactionMetaStore.instance.get(transaction.id);
    if (_isSplitParent) return FigureLock.split;
    if (meta.isLinked == null) return FigureLock.unknownOrigin;
    if (meta.isLinked == true) return FigureLock.fromBank;
    if (meta.transferPending) return FigureLock.unconfirmedTransfer;

    final isTransfer = meta.transferId != null || transferKinds.contains(meta.kind);
    return isTransfer ? FigureLock.transfer : FigureLock.none;
  }

  // The page can split a transaction and undo that while it is open
  bool get _isSplitParent {
    final id = transaction.id;
    if (id == null) return false;
    if (_splits.isSplitParent(id)) return true;
    return !_splits.isSplitStatusKnown(id) && transaction.splitParent == true;
  }

  String get date => lock.locksDate ? transaction.date : _date;

  set date(String date) {
    _date = date;
    notifyListeners();
  }

  String get nature => lock.locksAmount ? transaction.nature : _nature;

  set nature(String nature) {
    _nature = nature;
    notifyListeners();
  }

  /// Unsigned, as a plain decimal. Null when the stored one cannot be read and
  /// no other was entered.
  String? get amount => _enteredAmount ?? exactAmountOf(transaction);

  set amount(String? amount) {
    _enteredAmount = amount;
    notifyListeners();
  }

  bool get _isAmountEdited =>
      _enteredAmount != null && _enteredAmount != exactAmountOf(transaction);

  /// Whether a lock that appeared after the user's entries keeps them from
  /// being saved, such as a transfer match found by a sync.
  bool get hasBlockedEntries {
    final blocksAmount =
        lock.locksAmount && (_isAmountEdited || _nature != transaction.nature);
    final blocksDate = lock.locksDate && _date != transaction.date;
    return blocksAmount || blocksDate;
  }

  void discardBlockedEntries() {
    if (lock.locksAmount) {
      _enteredAmount = null;
      _nature = transaction.nature;
    }
    if (lock.locksDate) _date = transaction.date;
    notifyListeners();
  }

  bool get hasChanges => hasBlockedEntries || changes().isNotEmpty;

  /// What was entered, in the API's fields, and those in [resent] even when
  /// they are back at their old value.
  Map<String, Object> changes({Set<String> resent = const {}}) {
    final isAmountOpen = !lock.locksAmount;
    final amount = this.amount;
    final sendsAmount = isAmountOpen && (_isAmountEdited || resent.contains('amount'));
    final sendsNature =
        isAmountOpen && (_nature != transaction.nature || resent.contains('nature'));
    final sendsDate = !lock.locksDate && (_date != transaction.date || resent.contains('date'));

    return {
      if (sendsDate) 'date': _date,
      if (sendsAmount && amount != null) 'amount': amount,
      // Without it the server takes the amount for an expense
      if (sendsAmount || sendsNature) 'nature': _nature,
    };
  }
}

String toApiDate(DateTime date) => DateFormat('yyyy-MM-dd', 'en').format(date);
