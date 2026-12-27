import 'account_settings.dart';

List<Map<String, dynamic>> _objects(Object? list) => [
      for (final entry in list as List<dynamic>? ?? const [])
        Map<String, dynamic>.from(entry as Map),
    ];

DateTime? _time(Object? text) => text == null ? null : DateTime.parse(text.toString()).toLocal();

/// A settings page of the web that the signed-in user may open.
class WebSettingsPage {
  final String key;
  final String label;
  final String path;

  WebSettingsPage.fromJson(Map<String, dynamic> json)
      : key = json['key'].toString(),
        label = json['label'].toString(),
        path = json['path'].toString();
}

class BankConnection {
  final String id;
  final String type;
  final String name;
  final bool needsAttention;
  final bool isSyncing;
  final DateTime? lastSyncedAt;
  final bool lastSyncFailed;

  /// Null before the first sync.
  final String? latestSyncId;

  /// Whether the web shows it to this user. Null from an older server.
  final bool? isVisible;
  final bool canSync;
  final bool canCancel;
  final bool canSchedule;

  /// Null with the usual sync only.
  final int? syncIntervalMinutes;

  BankConnection._({
    required Map<String, dynamic> json,
    required Map<dynamic, dynamic> sync,
    required Map<dynamic, dynamic> controls,
  })  : id = json['id'].toString(),
        type = json['provider_type'].toString(),
        name = json['name'].toString(),
        needsAttention = json['requires_update'] == true || json['pending_account_setup'] == true,
        isSyncing = sync['syncing'] == true,
        lastSyncedAt = _time(sync['last_synced_at']),
        lastSyncFailed = (sync['latest'] as Map?)?['error'] != null,
        latestSyncId = (sync['latest'] as Map?)?['id']?.toString(),
        isVisible = json['visible'] as bool?,
        canSync = controls['can_sync'] == true,
        canCancel = controls['can_cancel'] == true,
        canSchedule = controls['can_schedule'] == true,
        syncIntervalMinutes = controls['sync_interval_minutes'] as int?;

  /// An older server sends no `controls`, so nothing can be done here.
  factory BankConnection.fromJson(Map<String, dynamic> json) => BankConnection._(
        json: json,
        sync: json['sync'] as Map? ?? const {},
        controls: json['controls'] as Map? ?? const {},
      );
}

class AiPrompt {
  final String key;
  final String title;
  final String subtitle;

  /// Null for a prompt that every provider gets.
  final String? provider;
  final String text;
  final bool isCustom;
  final String? warning;

  AiPrompt.fromJson(Map<String, dynamic> json)
      : key = json['key'].toString(),
        title = json['title'].toString(),
        subtitle = json['subtitle'].toString(),
        provider = json['provider'] as String?,
        text = json['text'].toString(),
        isCustom = json['custom'] == true,
        warning = json['warning'] as String?;

  String get name => provider == null ? title : '$title ($provider)';
}

typedef AiPrompts = ({int maxLength, List<AiPrompt> prompts});

AiPrompts aiPromptsFromJson(Map<String, dynamic> json) => (
      maxLength: json['max_length'] as int,
      prompts: _objects(json['prompts']).map(AiPrompt.fromJson).toList(),
    );

/// The switch of the classifier or of the merchant matcher.
class ClassifierRule {
  final String id;
  final String name;
  final String label;
  final String hint;
  final bool isActive;

  ClassifierRule.fromJson(Map<String, dynamic> json)
      : id = json['id'].toString(),
        name = json['name'].toString(),
        label = json['label'].toString(),
        hint = json['hint'].toString(),
        isActive = json['active'] == true;
}

/// In US dollars.
typedef AiCost = ({String name, num cost});

class AiCall {
  final DateTime createdAt;
  final String operation;
  final String model;
  final bool hasFailed;
  final int tokens;

  /// Null when the price of the model is unknown.
  final num? cost;

  AiCall.fromJson(Map<String, dynamic> json)
      : createdAt = DateTime.parse(json['created_at'].toString()).toLocal(),
        operation = json['operation'].toString(),
        model = json['model'].toString(),
        hasFailed = json['status'] == 'failed',
        tokens = (json['prompt_tokens'] as int) + (json['completion_tokens'] as int),
        cost = json['estimated_cost'] as num?;
}

class AiUsage {
  final int totalCalls;
  final int callsWithCost;
  final int totalTokens;
  final num totalCost;
  final DateTime pricesCheckedOn;
  final List<AiCost> byOperation;
  final List<AiCost> byModel;
  final List<AiCall> calls;

  AiUsage.fromJson(Map<String, dynamic> json)
      : totalCalls = json['total_calls'] as int,
        callsWithCost = json['calls_with_cost'] as int,
        totalTokens = json['total_tokens'] as int,
        totalCost = json['total_cost'] as num,
        pricesCheckedOn = DateTime.parse(json['prices_checked_on'].toString()),
        byOperation = _costs(json['by_operation']),
        byModel = _costs(json['by_model']),
        calls = _objects(json['calls']).map(AiCall.fromJson).toList();

  static List<AiCost> _costs(Object? list) => [
        for (final entry in _objects(list))
          (name: entry['name'].toString(), cost: entry['cost'] as num),
      ];
}

/// A code that lets someone sign up on the server.
class InviteCode {
  final String id;
  final String token;

  InviteCode.fromJson(Map<String, dynamic> json)
      : id = json['id'].toString(),
        token = json['token'].toString();
}

/// Settings of a self-hosted server, as the server describes them.
class InstanceSettingGroup {
  final String key;
  final String title;
  final String? note;
  final List<InstanceSettingField> fields;
  final List<InstanceSettingAction> actions;

  InstanceSettingGroup.fromJson(Map<String, dynamic> json)
      : key = json['key'].toString(),
        title = json['title'].toString(),
        note = json['note'] as String?,
        fields = _objects(json['fields']).map(InstanceSettingField.fromJson).toList(),
        actions = _objects(json['actions']).map(InstanceSettingAction.fromJson).toList();

  /// Whether people sign up with invite codes only.
  bool get takesInviteCodes =>
      fields.any((field) => field.key == 'onboarding_state' && field.text == 'invite_only');
}

typedef InstanceSettingGroupTitle = ({String key, String title});

InstanceSettingGroupTitle instanceSettingGroupTitleFromJson(Map<String, dynamic> json) =>
    (key: json['key'].toString(), title: json['title'].toString());

typedef InstanceSettingChange = ({InstanceSettingGroup? group, String? notice});

InstanceSettingChange instanceSettingChangeFromJson(Map<String, dynamic> json) {
  final group = json['group'] as Map<String, dynamic>?;
  return (
    group: group == null ? null : InstanceSettingGroup.fromJson(group),
    notice: json['notice'] as String?,
  );
}

enum InstanceSettingKind { toggle, text, url, secret, number, decimal, time, choice, choices, unknown }

class InstanceSettingField {
  final String key;
  final InstanceSettingKind kind;
  final String label;
  final String? hint;
  final String? placeholder;
  final Object? _value;
  final List<({SettingChoice choice, String? hint})> _choices;

  /// Set by an environment variable of the server.
  final bool isFixed;

  /// Whether something is set, also for a secret, which the server never sends.
  final bool isPresent;

  InstanceSettingField.fromJson(Map<String, dynamic> json)
      : key = json['key'].toString(),
        kind = _kindOf(json['kind']),
        label = json['label'].toString(),
        hint = json['hint'] as String?,
        placeholder = json['placeholder'] as String?,
        _value = json['value'],
        _choices = [
          for (final choice in _objects(json['choices']))
            (choice: SettingChoice.fromJson(choice), hint: choice['hint'] as String?),
        ],
        isFixed = json['fixed'] == true,
        isPresent = json['present'] == true;

  static InstanceSettingKind _kindOf(Object? name) => switch (name) {
        'switch' => InstanceSettingKind.toggle,
        _ => InstanceSettingKind.values.asNameMap()[name] ?? InstanceSettingKind.unknown,
      };

  bool get isOn => _value == true;
  String get text => _value?.toString() ?? '';
  List<SettingChoice> get choices => [for (final entry in _choices) entry.choice];

  /// The chosen ones of [InstanceSettingKind.choices].
  List<String> get chosen => [
        for (final value in _value as List<dynamic>? ?? const []) value.toString(),
      ];

  String? hintOf(SettingChoice choice) =>
      _choices.firstWhere((entry) => entry.choice.value == choice.value).hint;
}

class InstanceSettingAction {
  final String key;
  final String label;
  final String? hint;
  final String confirmTitle;
  final String confirmBody;
  final bool isDestructive;

  InstanceSettingAction.fromJson(Map<String, dynamic> json)
      : key = json['key'].toString(),
        label = json['label'].toString(),
        hint = json['hint'] as String?,
        confirmTitle = json['confirm_title'].toString(),
        confirmBody = json['confirm_body'].toString(),
        isDestructive = json['destructive'] == true;
}
