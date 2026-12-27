import '../models/account.dart';
import '../utils/json_parsing.dart';

Map<String, dynamic> _map(Object? json) => json is Map ? json.cast<String, dynamic>() : const {};

List<Map<String, dynamic>> _maps(Object? json) =>
    json is List ? [for (final entry in json.whereType<Map>()) entry.cast<String, dynamic>()] : const [];

/// An account with everything its form and its actions need.
class ManagedAccount {
  final Account account;

  /// A plain decimal.
  final String balance;
  final String notes;
  final bool isExcludedFromReports;
  final bool isLinked;
  final String? providerName;

  /// Null for a type without it.
  final bool? usesCategoryMatcher;

  /// Null for an account without trades.
  final String? costBasisMethod;
  final bool isDefault;
  final String? logoUrl;
  final bool hasRemovableLogo;

  final bool canEdit;
  final bool canDelete;
  final bool canUnlink;
  final bool canSetDefault;
  final bool canReconcile;

  /// The fields of the type, by the names the API takes them in.
  final Map<String, dynamic> typeDetails;

  /// Null unless it is a credit card.
  final CardSettings? cardSettings;

  /// What a change could not apply, although the rest of it was saved.
  final String? warning;

  const ManagedAccount({
    required this.account,
    required this.balance,
    required this.notes,
    required this.isExcludedFromReports,
    required this.isLinked,
    required this.providerName,
    required this.usesCategoryMatcher,
    required this.costBasisMethod,
    required this.isDefault,
    required this.logoUrl,
    required this.hasRemovableLogo,
    required this.canEdit,
    required this.canDelete,
    required this.canUnlink,
    required this.canSetDefault,
    required this.canReconcile,
    required this.typeDetails,
    required this.cardSettings,
    required this.warning,
  });

  factory ManagedAccount.fromJson(Map<String, dynamic> json) {
    final logo = _map(json['logo']);
    final abilities = _map(json['abilities']);
    final cardSettings = json['card_settings'];
    return ManagedAccount(
      account: Account.fromJson(json),
      balance: JsonParsing.parseString(json['balance_decimal']) ?? '0',
      notes: JsonParsing.parseString(json['notes']) ?? '',
      isExcludedFromReports: json['exclude_from_reports'] == true,
      isLinked: json['linked'] == true,
      providerName: JsonParsing.parseString(json['provider_name']),
      usesCategoryMatcher: json['enable_category_matcher'] as bool?,
      costBasisMethod: JsonParsing.parseString(json['cost_basis_method']),
      isDefault: json['is_default'] == true,
      logoUrl: JsonParsing.parseString(logo['url']),
      hasRemovableLogo: logo['removable'] == true,
      canEdit: abilities['edit'] == true,
      canDelete: abilities['delete'] == true,
      canUnlink: abilities['unlink'] == true,
      canSetDefault: abilities['set_default'] == true,
      canReconcile: abilities['reconcile'] == true,
      typeDetails: _map(json['type_details']),
      cardSettings: cardSettings is Map ? CardSettings.fromJson(_map(cardSettings)) : null,
      warning: JsonParsing.parseString(json['warning']),
    );
  }

  String get id => account.id;
  bool get isDisabled => account.status == 'disabled';
  bool get isActive => account.status == 'active';
  bool get isDraft => account.status == 'draft';
  bool get isProperty => account.accountType == 'property';
}

/// How the balance a bank reports for a card is read.
class CardSettings {
  /// Null when the bank connection has no such setting.
  final bool? treatsBalanceAsAvailableCredit;
  final bool hasBalanceSign;

  /// Null leaves it to the server.
  final String? balanceSign;

  const CardSettings({
    required this.treatsBalanceAsAvailableCredit,
    required this.hasBalanceSign,
    required this.balanceSign,
  });

  factory CardSettings.fromJson(Map<String, dynamic> json) => CardSettings(
        treatsBalanceAsAvailableCredit: json['treat_balance_as_available_credit'] as bool?,
        hasBalanceSign: json['has_balance_sign'] == true,
        balanceSign: JsonParsing.parseString(json['balance_sign_override']),
      );
}

/// A kind of account the user can add.
class AccountTypeOption {
  final String type;
  final String label;
  final bool isLiability;

  /// By the values the API takes.
  final Map<String, String> subtypes;

  const AccountTypeOption({
    required this.type,
    required this.label,
    required this.isLiability,
    required this.subtypes,
  });

  factory AccountTypeOption.fromJson(Map<String, dynamic> json) {
    final groups = _maps(json['subtype_groups']);
    final hasSeveralGroups = groups.length > 1;
    return AccountTypeOption(
      type: json['account_type'].toString(),
      label: json['label'].toString(),
      isLiability: json['classification'] == 'liability',
      subtypes: {
        for (final group in groups)
          for (final MapEntry(key: subtype, value: label) in _choices(group['subtypes']).entries)
            subtype: hasSeveralGroups ? '$label (${group['label']})' : label,
      },
    );
  }
}

Map<String, String> _choices(Object? json) => {
      for (final choice in _maps(json)) choice['value'].toString(): choice['label'].toString(),
    };

/// What the forms offer to choose from.
class AccountFormOptions {
  final String defaultCurrency;
  final DateTime defaultOpeningDate;
  final DateTime earliestDate;

  /// Names by code.
  final Map<String, String> currencies;
  final List<AccountTypeOption> types;
  final Map<String, String> rateTypes;
  final Map<String, String> dayCountConventions;
  final Map<String, String> insuranceRateTypes;
  final Map<String, String> taxTreatments;
  final Map<String, String> costBasisMethods;
  final Map<String, String> areaUnits;
  final Map<String, String> mileageUnits;
  final int maxTermMonths;

  /// Names by id.
  final Map<String, String> tags;

  const AccountFormOptions({
    required this.defaultCurrency,
    required this.defaultOpeningDate,
    required this.earliestDate,
    required this.currencies,
    required this.types,
    required this.rateTypes,
    required this.dayCountConventions,
    required this.insuranceRateTypes,
    required this.taxTreatments,
    required this.costBasisMethods,
    required this.areaUnits,
    required this.mileageUnits,
    required this.maxTermMonths,
    required this.tags,
  });

  factory AccountFormOptions.fromJson(Map<String, dynamic> json) => AccountFormOptions(
        defaultCurrency: json['default_currency'].toString(),
        defaultOpeningDate: DateTime.parse(json['default_opening_balance_date'].toString()),
        earliestDate: DateTime.parse(json['earliest_date'].toString()),
        currencies: {
          for (final currency in _maps(json['currencies']))
            currency['code'].toString(): currency['name'].toString(),
        },
        types: _maps(json['account_types']).map(AccountTypeOption.fromJson).toList(),
        rateTypes: _choices(json['rate_types']),
        dayCountConventions: _choices(json['day_count_conventions']),
        insuranceRateTypes: _choices(json['insurance_rate_types']),
        taxTreatments: _choices(json['tax_treatments']),
        costBasisMethods: _choices(json['cost_basis_methods']),
        areaUnits: _choices(json['area_units']),
        mileageUnits: _choices(json['mileage_units']),
        maxTermMonths: json['max_term_months'] as int,
        tags: {
          for (final tag in _maps(json['tags'])) tag['id'].toString(): tag['name'].toString(),
        },
      );

  AccountTypeOption typeOf(String accountType) => types.firstWhere(
        (option) => option.type == accountType,
        orElse: () => AccountTypeOption(
          type: accountType,
          label: accountType,
          isLiability: false,
          subtypes: const {},
        ),
      );
}

/// Someone in the household the owner can share an account with.
class SharingMember {
  final String userId;
  final String name;
  final bool isShared;

  /// Null while it is not shared.
  final String? permission;

  const SharingMember({
    required this.userId,
    required this.name,
    required this.isShared,
    required this.permission,
  });

  factory SharingMember.fromJson(Map<String, dynamic> json) => SharingMember(
        userId: json['user_id'].toString(),
        name: json['name'].toString(),
        isShared: json['shared'] == true,
        permission: JsonParsing.parseString(json['permission']),
      );
}

class AccountSharing {
  final String? ownerName;
  final bool canManage;
  final String? permission;

  /// Null for the owner, whose finances always include it.
  final bool? isInFinances;
  final List<String> permissions;

  /// Empty unless the user [canManage] them.
  final List<SharingMember> members;

  const AccountSharing({
    required this.ownerName,
    required this.canManage,
    required this.permission,
    required this.isInFinances,
    required this.permissions,
    required this.members,
  });

  factory AccountSharing.fromJson(Map<String, dynamic> json) => AccountSharing(
        ownerName: JsonParsing.parseString(json['owner_name']),
        canManage: json['can_manage'] == true,
        permission: JsonParsing.parseString(json['permission']),
        isInFinances: json['include_in_finances'] as bool?,
        permissions: (json['permissions'] as List? ?? const []).cast<String>(),
        members: _maps(json['members']).map(SharingMember.fromJson).toList(),
      );
}

/// An icon the server found for the institution.
class LogoCandidate {
  final String choice;
  final String label;

  /// A data or web address.
  final Uri image;
  final bool isCurrent;

  const LogoCandidate({
    required this.choice,
    required this.label,
    required this.image,
    required this.isCurrent,
  });

  factory LogoCandidate.fromJson(Map<String, dynamic> json) => LogoCandidate(
        choice: json['choice'].toString(),
        label: json['label'].toString(),
        image: Uri.parse(json['image'].toString()),
        isCurrent: json['current'] == true,
      );
}
