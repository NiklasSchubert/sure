import 'dart:convert';

/// One "if" of a rule, or a group of them.
class RuleCondition {
  static const groupType = 'compound';

  final String? id;
  final String type;
  final String operator;
  final String? value;

  /// The name of a chosen [value]. Null when the user cannot see it.
  final String? valueLabel;

  /// Of a group.
  final List<RuleCondition> parts;
  final bool _isSaved;

  const RuleCondition({
    this.id,
    required this.type,
    required this.operator,
    this.value,
    this.valueLabel,
    this.parts = const [],
  }) : _isSaved = false;

  RuleCondition.fromJson(Map<String, dynamic> json)
      : id = json['id']?.toString(),
        type = json['condition_type']?.toString() ?? '',
        operator = json['operator']?.toString() ?? '',
        value = json['value']?.toString(),
        valueLabel = json['value_label']?.toString(),
        parts = [for (final part in jsonMaps(json['sub_conditions'])) RuleCondition.fromJson(part)],
        _isSaved = true;

  bool get isGroup => type == groupType;

  RuleCondition withParts(List<RuleCondition> parts) =>
      RuleCondition(id: id, type: type, operator: operator, parts: parts);

  /// An untouched part goes by its id alone, so that the server keeps even
  /// what this app does not know of it.
  Map<String, dynamic> toDefinition() => _isSaved
      ? {'id': id}
      : {
          if (id != null) 'id': id,
          'condition_type': type,
          'operator': operator,
          if (isGroup)
            'sub_conditions': [for (final part in parts) part.toDefinition()]
          else
            'value': value,
        };
}

class RuleAction {
  static const splitType = 'split_transaction';
  static const tagsType = 'set_transaction_tags';

  final String? id;
  final String type;

  /// Several ids are separated by commas.
  final String? value;
  final String? valueLabel;

  /// Null unless this action splits in a way the app understands.
  final List<RuleSplit>? splits;
  final bool _isSaved;

  const RuleAction({
    this.id,
    required this.type,
    this.value,
    this.valueLabel,
    this.splits,
  }) : _isSaved = false;

  RuleAction.fromJson(Map<String, dynamic> json)
      : id = json['id']?.toString(),
        type = json['action_type']?.toString() ?? '',
        value = json['value']?.toString(),
        valueLabel = json['value_label']?.toString(),
        splits = json['action_type'] == splitType ? RuleSplit.parseAll(json['value']) : null,
        _isSaved = true;

  Map<String, dynamic> toDefinition() {
    if (_isSaved) return {'id': id};

    final splits = this.splits;
    return {
      if (id != null) 'id': id,
      'action_type': type,
      if (splits != null)
        'split_rows': [for (final split in splits) split.toJson()]
      else
        'value': type == tagsType ? value?.split(',') : value,
    };
  }
}

/// One part of the transaction a rule splits.
class RuleSplit {
  static const fixed = 'fixed';
  static const percentage = 'percentage';
  static const _fields = {'type', 'name', 'share', 'category_id', 'merchant_id', 'tag_ids'};

  final String type;
  final String name;

  /// An amount, or percent of what the fixed amounts leave.
  final String share;
  final String? categoryId;
  final String? merchantId;
  final List<String> tagIds;

  const RuleSplit({
    required this.type,
    required this.name,
    required this.share,
    this.categoryId,
    this.merchantId,
    this.tagIds = const [],
  });

  bool get isFixed => type == fixed;

  /// Null for a split with anything this app would lose when saving it.
  static List<RuleSplit>? parseAll(Object? value) {
    final Object? config;
    try {
      config = jsonDecode('$value');
    } on FormatException {
      return null;
    }
    if (config is! Map || config.length != 1 || config['splits'] is! List) return null;

    final rows = config['splits'] as List;
    final splits = rows.map(_parse).nonNulls.toList();
    return splits.length == rows.length ? splits : null;
  }

  static RuleSplit? _parse(Object? row) {
    if (row is! Map || !_fields.containsAll(row.keys)) return null;
    final type = row['type'];
    if (type != fixed && type != percentage) return null;
    final tagIds = row['tag_ids'];
    return RuleSplit(
      type: '$type',
      name: row['name']?.toString() ?? '',
      share: row['share']?.toString() ?? '',
      categoryId: row['category_id']?.toString(),
      merchantId: row['merchant_id']?.toString(),
      tagIds: [if (tagIds is List) for (final id in tagIds) '$id'],
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        'name': name,
        'share': share,
        'category_id': categoryId,
        'merchant_id': merchantId,
        'tag_ids': tagIds,
      };
}

class TransactionRule {
  final String id;
  final String? name;
  final bool isActive;

  /// As the server writes it. Older transactions are left alone.
  final String? effectiveDate;
  final String? groupId;
  final bool stopsProcessing;
  final bool appliesImmediately;
  final List<RuleCondition> conditions;
  final List<RuleAction> actions;

  /// Names the state of [conditions] and [actions], so that the server can tell
  /// when an edit was made from others than it has by now.
  final String? definitionVersion;

  TransactionRule.fromJson(Map<String, dynamic> json)
      : id = json['id']?.toString() ?? '',
        name = _presence(json['name']),
        isActive = json['active'] == true,
        effectiveDate = _presence(json['effective_date']),
        groupId = _presence(json['rule_group_id']),
        stopsProcessing = json['stop_processing'] == true,
        appliesImmediately = json['apply_immediately'] == true,
        conditions = [for (final part in jsonMaps(json['conditions'])) RuleCondition.fromJson(part)],
        actions = [for (final part in jsonMaps(json['actions'])) RuleAction.fromJson(part)],
        definitionVersion = json['definition_version']?.toString();
}

class RuleGroup {
  final String id;
  final String name;

  RuleGroup.fromJson(Map<dynamic, dynamic> json)
      : id = json['id']?.toString() ?? '',
        name = json['name']?.toString() ?? '';
}

/// A group with its rules, or a single rule without a group.
class RuleListItem {
  /// Names the item when the order changes.
  final String key;
  final RuleGroup? group;
  final List<TransactionRule> rules;

  const RuleListItem({required this.key, required this.group, required this.rules});

  factory RuleListItem.fromJson(Map<String, dynamic> json) {
    final group = json['group'];
    return RuleListItem(
      key: json['key']?.toString() ?? '',
      group: group is Map ? RuleGroup.fromJson(group) : null,
      rules: [for (final rule in jsonMaps(json['rules'])) TransactionRule.fromJson(rule)],
    );
  }

  RuleListItem withRules(List<TransactionRule> rules) =>
      RuleListItem(key: key, group: group, rules: rules);
}

/// All rules in the order they run in.
class RuleLayout {
  final bool canEdit;
  final List<RuleListItem> items;

  const RuleLayout({required this.canEdit, required this.items});

  factory RuleLayout.fromJson(Map<String, dynamic> json) => RuleLayout(
        canEdit: json['can_edit'] == true,
        items: [for (final item in jsonMaps(json['items'])) RuleListItem.fromJson(item)],
      );

  RuleLayout withItems(List<RuleListItem> items) => RuleLayout(canEdit: canEdit, items: items);
}

class RuleRun {
  final String? ruleId;
  final String? ruleName;
  final String status;
  final String executionType;
  final int processed;
  final int modified;
  final DateTime? executedAt;
  final String? error;

  RuleRun.fromJson(Map<String, dynamic> json)
      : ruleId = json['rule_id']?.toString(),
        ruleName = _presence(json['rule_name']),
        status = json['status']?.toString() ?? '',
        executionType = json['execution_type']?.toString() ?? '',
        processed = _count(json['transactions_processed']) ?? 0,
        modified = _count(json['transactions_modified']) ?? 0,
        executedAt = DateTime.tryParse('${json['executed_at']}')?.toLocal(),
        error = _presence(json['error_message']);

  bool get isPending => status == 'pending';
  bool get hasFailed => status == 'failed';
}

class RuleMatch {
  final String name;
  final String date;

  /// Negative for income.
  final String amount;
  final String currency;
  final String accountName;
  final String? categoryName;

  RuleMatch.fromJson(Map<String, dynamic> json)
      : name = json['name']?.toString() ?? '',
        date = json['date']?.toString() ?? '',
        amount = json['amount_decimal']?.toString() ?? '0',
        currency = json['currency']?.toString() ?? '',
        accountName = json['account_name']?.toString() ?? '',
        categoryName = _presence(json['category_name']);
}

/// What a rule matches now, and what running it would mean.
class RulePreview {
  /// In the whole family. Null when the server could not count them.
  final int? matchCount;

  /// In the accounts the user can see. Null when it is not known.
  final int? visibleMatchCount;
  final List<RuleMatch> sample;
  final int activeRulesAbove;
  final RuleAiEstimate? aiEstimate;

  RulePreview.fromJson(Map<String, dynamic> json)
      : matchCount = _count(json['match_count']),
        visibleMatchCount = _count(json['visible_match_count']),
        sample = [for (final match in jsonMaps(json['sample'])) RuleMatch.fromJson(match)],
        activeRulesAbove = _count(json['active_rules_above_count']) ?? 0,
        aiEstimate = switch (json['ai_estimate']) {
          final Map<dynamic, dynamic> estimate => RuleAiEstimate.fromJson(estimate),
          _ => null,
        };
}

class RuleAiEstimate {
  /// Null when the price is unknown.
  final double? costUsd;

  RuleAiEstimate.fromJson(Map<dynamic, dynamic> json)
      : costUsd = double.tryParse('${json['cost_usd']}');
}

String? _presence(Object? text) => text == null || '$text'.isEmpty ? null : '$text';

int? _count(Object? number) => number is int ? number : null;

/// The objects in [list], which may be missing.
Iterable<Map<String, dynamic>> jsonMaps(Object? list) =>
    list is List ? list.whereType<Map<String, dynamic>>() : const [];
