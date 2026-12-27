import 'managed_account.dart';
import 'minor_units.dart';
import 'strings/managed_account_strings.dart';

/// A field of the form for one type of account. [name] is what the API calls it.
sealed class AccountField {
  final String name;
  final String label;
  final String? hint;
  final bool isRequired;

  const AccountField(this.name, this.label, {this.hint, this.isRequired = false});
}

class AccountTextField extends AccountField {
  const AccountTextField(super.name, super.label);
}

class AccountNumberField extends AccountField {
  static const _decimalsOfMoney = 4;

  /// An amount has no more than its currency.
  final int decimals;

  /// Before the point.
  final int digits;
  final int? least;
  final int? most;
  final bool isAmount;
  final bool isPercentage;

  const AccountNumberField(
    super.name,
    super.label, {
    this.decimals = 0,
    this.digits = 9,
    this.least,
    this.most,
  })  : isAmount = false,
        isPercentage = false;

  const AccountNumberField.amount(
    super.name,
    super.label, {
    this.decimals = _decimalsOfMoney,
    this.digits = maxStoredWholeDigits,
    super.isRequired,
  })  : least = null,
        most = null,
        isAmount = true,
        isPercentage = false;

  const AccountNumberField.percent(super.name, super.label, {required this.decimals})
      : digits = 3,
        least = null,
        most = null,
        isAmount = false,
        isPercentage = true;
}

class AccountDateField extends AccountField {
  final DateTime? earliest;
  final DateTime? latest;

  const AccountDateField(
    super.name,
    super.label, {
    super.hint,
    super.isRequired,
    this.earliest,
    this.latest,
  });
}

class AccountChoiceField extends AccountField {
  final Map<String, String> choices;

  /// What choosing nothing is called. Null when that is not possible.
  final String? noneLabel;

  const AccountChoiceField(
    super.name,
    super.label, {
    required this.choices,
    this.noneLabel,
    super.hint,
    super.isRequired,
  });
}

class AccountSwitchField extends AccountField {
  const AccountSwitchField(super.name, super.label, {super.hint});
}

/// Only for loans whose rate can change.
class LoanRateChangesField extends AccountField {
  const LoanRateChangesField(super.name, super.label, {super.hint});
}

/// Marks the fields of the address, which the API takes as an object.
const addressPrefix = 'address.';

const _daysOfMonth = 31;
const _digitsOfCardAmounts = 8;
const _decimalsOfCardAmounts = 2;
const _earliestCarYear = 1900;
const _earliestHouseYear = 1500;

/// The fields below the balance, as the web's form of [accountType] has them.
List<AccountField> fieldsOfType(
  String accountType, {
  required AccountFormOptions options,
  required ManagedAccountStrings strings,
  required ManagedAccount? account,
  required DateTime today,
}) {
  final subtypes = options.typeOf(accountType).subtypes;
  final subtype = AccountChoiceField(
    'subtype',
    switch (accountType) {
      'loan' => strings.loanSubtype,
      'property' => strings.propertyType,
      _ => strings.subtype,
    },
    choices: subtypes,
    noneLabel: strings.none,
    isRequired: accountType == 'property',
  );
  return [
    if (subtypes.isNotEmpty) subtype,
    ...switch (accountType) {
      'loan' => _loanFields(options, strings, today),
      'credit_card' => _creditCardFields(strings),
      'vehicle' => _vehicleFields(options, strings, account, today),
      'property' => _propertyFields(options, strings, today),
      'crypto' => [
          AccountChoiceField(
            'tax_treatment',
            strings.taxTreatment,
            choices: options.taxTreatments,
            hint: strings.taxTreatmentHint,
          ),
        ],
      _ => const <AccountField>[],
    },
  ];
}

List<AccountField> _loanFields(
  AccountFormOptions options,
  ManagedAccountStrings strings,
  DateTime today,
) =>
    [
      AccountNumberField.amount('initial_balance', strings.initialBalance, isRequired: true),
      AccountNumberField.percent('interest_rate', strings.interestRate, decimals: 3),
      AccountChoiceField('rate_type', strings.rateType, choices: options.rateTypes),
      LoanRateChangesField('rate_changes', strings.rateChanges, hint: strings.rateChangesHint),
      AccountNumberField.amount('down_payment', strings.downPayment),
      AccountDateField(
        'start_date',
        strings.startDate,
        hint: strings.startDateHint,
        earliest: DateTime(1950),
        latest: today,
      ),
      AccountNumberField(
        'term_months',
        strings.termMonths,
        least: 1,
        most: options.maxTermMonths,
      ),
      AccountChoiceField(
        'day_count_convention',
        strings.dayCount,
        choices: options.dayCountConventions,
        hint: strings.dayCountHint,
      ),
      AccountNumberField.percent('insurance_rate', strings.insuranceRate, decimals: 4),
      AccountChoiceField(
        'insurance_rate_type',
        strings.insuranceRateType,
        choices: options.insuranceRateTypes,
        noneLabel: strings.none,
        hint: strings.insuranceHint,
      ),
      AccountSwitchField(
        'principal_only_transfers',
        strings.principalOnly,
        hint: strings.principalOnlyHint,
      ),
    ];

List<AccountField> _creditCardFields(ManagedAccountStrings strings) {
  final days = {
    for (var day = 1; day <= _daysOfMonth; day++) '$day': strings.dayOfMonth(day),
  };
  AccountNumberField amount(String name, String label) => AccountNumberField.amount(
        name,
        label,
        decimals: _decimalsOfCardAmounts,
        digits: _digitsOfCardAmounts,
      );
  return [
    amount('available_credit', strings.availableCredit),
    amount('minimum_payment', strings.minimumPayment),
    AccountNumberField.percent('apr', strings.apr, decimals: 2),
    amount('annual_fee', strings.annualFee),
    AccountDateField('expiration_date', strings.expirationDate),
    AccountChoiceField(
      'statement_close_day',
      strings.statementCloseDay,
      choices: days,
      noneLabel: strings.none,
    ),
    AccountChoiceField(
      'due_day',
      strings.dueDay,
      choices: days,
      noneLabel: strings.none,
      hint: strings.statementCycleHint,
    ),
  ];
}

List<AccountField> _vehicleFields(
  AccountFormOptions options,
  ManagedAccountStrings strings,
  ManagedAccount? account,
  DateTime today,
) {
  final isLinked = account?.isLinked ?? false;
  return [
    AccountTextField('make', strings.make),
    AccountTextField('model', strings.model),
    AccountNumberField('year', strings.year, least: _earliestCarYear, most: today.year + 1),
    AccountNumberField('mileage_value', strings.mileage),
    AccountChoiceField('mileage_unit', strings.unit, choices: options.mileageUnits),
    if (!isLinked)
      AccountNumberField.amount('initial_balance', strings.purchasePrice),
    // A new one has the opening date
    if (account != null && !isLinked)
      AccountDateField(
        'purchase_date',
        strings.purchaseDate,
        isRequired: true,
        earliest: options.earliestDate,
        latest: today,
      ),
  ];
}

List<AccountField> _propertyFields(
  AccountFormOptions options,
  ManagedAccountStrings strings,
  DateTime today,
) =>
    [
      AccountNumberField(
        'year_built',
        strings.year,
        least: _earliestHouseYear,
        most: today.year,
      ),
      AccountNumberField('area_value', strings.area),
      AccountChoiceField('area_unit', strings.areaUnit, choices: options.areaUnits),
      AccountTextField('${addressPrefix}line1', strings.street),
      AccountTextField('${addressPrefix}postal_code', strings.postalCode),
      AccountTextField('${addressPrefix}locality', strings.city),
      AccountTextField('${addressPrefix}region', strings.region),
      AccountTextField('${addressPrefix}country', strings.country),
      if (options.tags.isNotEmpty)
        AccountChoiceField(
          'cost_tag_id',
          strings.costTag,
          choices: options.tags,
          noneLabel: strings.noTag,
          hint: strings.costTagHint,
        ),
    ];
