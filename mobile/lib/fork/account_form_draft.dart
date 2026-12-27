import 'package:flutter/widgets.dart';

import 'account_form_fields.dart';
import 'decimal_text.dart';
import 'managed_account.dart';

const fixedRateType = 'fixed';

/// A rate change of a loan while it is edited.
class RateChangeDraft {
  final key = UniqueKey();
  final TextEditingController rate;
  DateTime? effectiveDate;

  RateChangeDraft({this.effectiveDate, String? rate})
      : rate = TextEditingController(text: rate == null ? '' : decimalInput(rate));

  Map<String, dynamic> toJson() => {
        'effective_date': isoDate(effectiveDate),
        'rate': parseDecimalInput(rate.text),
      };
}

String? isoDate(DateTime? date) => date?.toIso8601String().substring(0, 10);

/// What the user entered so far for the fields of one type of account, and what
/// of it the server has to be told.
class AccountTypeDraft {
  final ManagedAccount? account;
  final List<AccountField> fields;
  final _controllers = <String, TextEditingController>{};
  final _picked = <String, Object?>{};
  final List<RateChangeDraft> rateChanges;
  late final Map<String, dynamic> _initial;

  AccountTypeDraft({required this.account, required this.fields})
      : rateChanges = _storedRateChanges(account) {
    for (final field in fields) {
      _read(field, _stored(field.name));
    }
    _initial = _entered();
  }

  static List<RateChangeDraft> _storedRateChanges(ManagedAccount? account) => [
        for (final row in account?.typeDetails['rate_changes'] as List? ?? const [])
          if (row is Map)
            RateChangeDraft(
              effectiveDate: DateTime.tryParse('${row['effective_date']}'),
              rate: row['rate']?.toString(),
            ),
      ];

  Object? _stored(String name) {
    final account = this.account;
    if (account == null) return null;
    if (name == 'subtype') return account.account.subtype;
    if (!name.startsWith(addressPrefix)) return account.typeDetails[name];
    final address = account.typeDetails['address'];
    return address is Map ? address[name.substring(addressPrefix.length)] : null;
  }

  void _read(AccountField field, Object? stored) {
    switch (field) {
      case AccountTextField():
        _controllers[field.name] = TextEditingController(text: stored?.toString());
      case AccountNumberField():
        final text = stored == null ? '' : decimalInput(stored.toString());
        _controllers[field.name] = TextEditingController(text: text);
      case AccountDateField():
        _picked[field.name] = DateTime.tryParse('$stored');
      case AccountChoiceField():
        final canBeNone = field.noneLabel != null;
        final fallback = canBeNone ? null : field.choices.keys.firstOrNull;
        _picked[field.name] = stored?.toString() ?? (account == null ? fallback : null);
      case AccountSwitchField():
        _picked[field.name] = stored == true;
      case LoanRateChangesField():
        break;
    }
  }

  List<Listenable> get listenables => [
        ..._controllers.values,
        for (final change in rateChanges) change.rate,
      ];

  TextEditingController controllerOf(AccountField field) => _controllers[field.name]!;

  Object? pickedOf(AccountField field) => _picked[field.name];

  void pick(AccountField field, Object? picked) => _picked[field.name] = picked;

  /// Whether the loan's rate can change, so that the changes matter.
  bool get hasVariableRate {
    final rateType = _picked['rate_type'];
    return rateType != null && rateType != fixedRateType;
  }

  /// Whether the field still shows what the server has, which may be more exact
  /// than what can be entered.
  bool isUntouched(AccountNumberField field) =>
      account != null && _enteredIn(field) == _initial[field.name];

  Object? _enteredIn(AccountField field) => switch (field) {
        AccountTextField() => controllerOf(field).text.trim(),
        AccountNumberField() => parseDecimalInput(controllerOf(field).text),
        AccountDateField() => isoDate(_picked[field.name] as DateTime?),
        AccountChoiceField() || AccountSwitchField() => _picked[field.name],
        LoanRateChangesField() => [for (final change in rateChanges) change.toJson()],
      };

  Map<String, dynamic> _entered() => {for (final field in fields) field.name: _enteredIn(field)};

  static bool _isSame(Object? one, Object? other) => one.toString() == other.toString();

  Set<String> get _changedNames => {
        for (final MapEntry(key: name, value: entered) in _entered().entries)
          if (!_isSame(entered, _initial[name])) name,
      };

  bool get isChanged => _changedNames.isNotEmpty;

  /// The fields of an account to create, without those left empty.
  Map<String, dynamic> toCreate() {
    final given = {
      for (final MapEntry(key: name, value: entered) in _entered().entries)
        if (entered != null && entered != '') name: entered,
    };
    return _toRequest(given, hasRateChanges: hasVariableRate && rateChanges.isNotEmpty);
  }

  /// Only the fields that changed: others can be newer on the server.
  Map<String, dynamic> toUpdate() {
    final entered = _entered();
    final changed = _changedNames;
    final hasPurchaseChange =
        changed.contains('purchase_date') || (_isVehicle && changed.contains('initial_balance'));
    final sent = {
      for (final MapEntry(key: name, value: text) in entered.entries)
        if (changed.contains(name)) name: text,
      // Tells the server what the price was when it was changed
      if (hasPurchaseChange) ...{
        'initial_balance': entered['initial_balance'],
        'initial_balance_shown': _initial['initial_balance'],
        'purchase_date': entered['purchase_date'],
      },
    };
    return _toRequest(
      sent,
      hasRateChanges: hasVariableRate && changed.contains('rate_changes'),
    );
  }

  bool get _isVehicle => account?.account.accountType == 'vehicle';

  Map<String, dynamic> _toRequest(Map<String, dynamic> entered, {required bool hasRateChanges}) {
    final address = {
      for (final MapEntry(key: name, value: text) in entered.entries)
        if (name.startsWith(addressPrefix)) name.substring(addressPrefix.length): text,
    };
    final details = {
      for (final MapEntry(key: name, value: text) in entered.entries)
        if (name != 'subtype' && name != 'rate_changes' && !name.startsWith(addressPrefix))
          name: text,
      if (address.isNotEmpty) 'address': address,
      if (hasRateChanges) ...{
        'rate_changes': entered['rate_changes'],
        if (account != null)
          'rate_schedule_snapshot': account?.typeDetails['rate_schedule_snapshot'],
      },
    };
    return {
      if (entered.containsKey('subtype')) 'subtype': entered['subtype'],
      if (details.isNotEmpty) 'type_details': details,
    };
  }

  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final change in rateChanges) {
      change.rate.dispose();
    }
  }
}
