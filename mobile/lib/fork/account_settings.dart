/// A choice the server offers for a setting, as the web's forms word it.
class SettingChoice {
  final String value;
  final String label;

  const SettingChoice({required this.value, required this.label});

  factory SettingChoice.fromJson(Map<String, dynamic> json) =>
      SettingChoice(value: json['value'].toString(), label: json['label'].toString());
}

class SettingChoices {
  final Map<String, dynamic> _json;

  const SettingChoices(this._json);

  List<SettingChoice> get languages => _choices('languages');
  List<SettingChoice> get timezones => _choices('timezones');
  List<SettingChoice> get countries => _choices('countries');
  List<SettingChoice> get dateFormats => _choices('date_formats');
  List<SettingChoice> get currencies => _choices('currencies');
  List<SettingChoice> get accountOrders => _choices('account_orders');

  List<SettingChoice> _choices(String setting) => [
        for (final choice in _json[setting] as List<dynamic>? ?? const [])
          SettingChoice.fromJson(Map<String, dynamic>.from(choice as Map)),
      ];
}

/// Settings by the names the API gives them.
sealed class Settings {
  final Map<String, dynamic> _json;

  const Settings(this._json);

  /// `admin`, `member`, `guest` or `super_admin`, of the signed-in user.
  String get role => textOf('role') ?? '';

  /// Whether the signed-in user may change [field]. The server checks it too.
  bool canChange(String field) =>
      (_json['changeable_fields'] as List<dynamic>? ?? const []).contains(field);

  bool isOn(String field) => _json[field] == true;

  /// Null when there is none.
  String? textOf(String field) {
    final text = _json[field]?.toString() ?? '';
    return text.isEmpty ? null : text;
  }
}

/// The signed-in user as the server knows them.
class UserSettings extends Settings {
  const UserSettings(super._json);

  Map<String, dynamic> toJson() => _json;

  String get email => textOf('email') ?? '';

  /// The new address while its confirmation is pending.
  String? get unconfirmedEmail => textOf('unconfirmed_email');
  String? get firstName => textOf('first_name');
  String? get lastName => textOf('last_name');
  String get displayName => textOf('display_name') ?? email;

  /// Another one after each change. Null without a picture.
  String? get pictureId => textOf('picture_id');
  bool get isAiAvailable => isOn('ai_available');
}

class HouseholdSettings extends Settings {
  const HouseholdSettings(super._json);

  String? get name => textOf('name');
  String get currency => textOf('currency') ?? '';
  bool get isGroup => textOf('moniker') == 'Group';

  /// With [currency].
  Set<String> get enabledCurrencies =>
      {...(_json['enabled_currencies'] as List<dynamic>? ?? const []).map((code) => '$code')};
  int get monthStartDay => _json['month_start_day'] as int? ?? 1;
}

/// What another member may do with the signed-in user's personal budget.
class BudgetShare {
  final String memberId;
  final String memberName;

  /// `read_only` or `read_write`, null without access.
  final String? permission;

  const BudgetShare({required this.memberId, required this.memberName, required this.permission});

  factory BudgetShare.fromJson(Map<String, dynamic> json) => BudgetShare(
        memberId: json['id'].toString(),
        memberName: json['name'].toString(),
        permission: json['permission'] as String?,
      );
}
