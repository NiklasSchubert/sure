import 'dart:convert';

import 'package:http/http.dart' as http;

Map<String, dynamic> conditionJson(
  String id, {
  String type = 'transaction_name',
  String operator = 'like',
  String? value = 'coffee',
  String? label,
  List<Map<String, dynamic>> parts = const [],
}) =>
    {
      'id': id,
      'condition_type': type,
      'operator': operator,
      'value': value,
      'value_label': label ?? value,
      'sub_conditions': parts,
    };

Map<String, dynamic> actionJson(
  String id, {
  String type = 'set_transaction_category',
  String? value = 'food',
  String? label = 'Food',
}) =>
    {'id': id, 'action_type': type, 'value': value, 'value_label': label};

Map<String, dynamic> ruleJson(
  String id, {
  String? name,
  bool active = true,
  List<Map<String, dynamic>>? conditions,
  List<Map<String, dynamic>>? actions,
  String version = 'v1',
}) =>
    {
      'id': id,
      'name': name,
      'active': active,
      'effective_date': null,
      'rule_group_id': null,
      'stop_processing': false,
      'apply_immediately': false,
      'conditions': conditions ?? [conditionJson('$id-c')],
      'actions': actions ?? [actionJson('$id-a')],
      'definition_version': version,
    };

Map<String, dynamic> singleItem(Map<String, dynamic> rule) => {
      'key': 'rule:${rule['id']}',
      'group': null,
      'rules': [rule],
    };

Map<String, dynamic> groupItem(String id, String name, List<Map<String, dynamic>> rules) => {
      'key': 'group:$id',
      'group': {'id': id, 'name': name},
      'rules': rules,
    };

const _textOperators = [
  {'value': 'like', 'label': 'Contains', 'needs_value': true},
  {'value': 'is_null', 'label': 'Is empty', 'needs_value': false},
];
const _selectOperators = [
  {'value': '=', 'label': 'Equal to', 'needs_value': true},
];

const ruleOptionsJson = {
  'conditions': [
    {
      'condition_type': 'transaction_name', 'label': 'Transaction name', 'value_type': 'text',
      'operators': _textOperators, 'choices': <Object>[], //
    },
    {
      'condition_type': 'transaction_amount', 'label': 'Transaction amount', 'value_type': 'number',
      'operators': [
        {'value': '>', 'label': 'Greater than', 'needs_value': true},
      ],
      'choices': <Object>[], //
    },
    {
      'condition_type': 'transaction_account', 'label': 'Transaction account',
      'value_type': 'select', 'operators': _selectOperators,
      'choices': [
        {'value': 'giro', 'label': 'Giro'},
        {'value': 'cash', 'label': 'Cash'},
      ], //
    },
    {
      'condition_type': 'moon_phase', 'label': 'Moon phase', 'value_type': 'orbit',
      'operators': _selectOperators, 'choices': <Object>[], //
    },
  ],
  'compound_operators': ['and', 'or'],
  'actions': [
    {
      'action_type': 'set_transaction_category', 'label': 'Set transaction category',
      'value_type': 'select',
      'choices': [
        {'value': 'food', 'label': 'Food'},
        {'value': 'fun', 'label': 'Fun'},
      ], //
    },
    {
      'action_type': 'set_transaction_name', 'label': 'Set transaction name',
      'value_type': 'text', 'choices': <Object>[], //
    },
    {
      'action_type': 'exclude_transaction', 'label': 'Exclude', 'value_type': 'function',
      'choices': <Object>[], //
    },
    {
      'action_type': 'split_transaction', 'label': 'Split', 'value_type': 'split',
      'choices': <Object>[], //
    },
  ],
  'split': {
    'types': ['fixed', 'percentage'], 'min_rows': 2, 'max_rows': 20,
    'merchants': [
      {'value': 'bakery', 'label': 'Bakery'},
    ], //
  },
  'rule_groups': [
    {'id': 'g1', 'name': 'Everyday'},
  ],
};

const rulePreviewJson = {
  'match_count': 3,
  'visible_match_count': 2,
  'sample': [
    {
      'id': 't1', 'date': '2026-12-01', 'name': 'Coffee bar', 'amount': '€4.50',
      'amount_decimal': '4.5', 'currency': 'EUR', 'account_name': 'Giro',
      'category_name': null, 'merchant_name': null, //
    },
    {
      'id': 't2', 'date': '2026-11-30', 'name': 'Coffee refund', 'amount': '-€2.00',
      'amount_decimal': '-2.0', 'currency': 'EUR', 'account_name': 'Giro',
      'category_name': 'Food', 'merchant_name': null, //
    },
  ],
};

http.Response jsonAnswer(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// Answers like the server and keeps what was sent.
class RuleServer {
  List<Map<String, dynamic>> items;
  bool canEdit;
  List<Map<String, dynamic>> runs = const [];

  /// Takes the place of an answer when it returns one.
  http.Response? Function(http.Request request)? override;

  /// Of requests that change something, as "METHOD path body".
  final List<String> writes = [];
  final List<Map<String, dynamic>> previews = [];

  RuleServer(this.items, {this.canEdit = true});

  Map<String, dynamic> get layout => {'can_edit': canEdit, 'items': items};

  Future<http.Response> answer(http.Request request) async {
    final path = request.url.path.replaceFirst('/api/v1/', '');
    final isPreview = path.endsWith('preview');
    if (isPreview) previews.add((jsonDecode(request.body) as Map).cast());
    if (request.method != 'GET' && !isPreview) {
      writes.add('${request.method} $path ${request.body}'.trim());
    }

    final overridden = override?.call(request);
    if (overridden != null) return overridden;
    if (isPreview) return jsonAnswer({'data': rulePreviewJson});
    if (request.method == 'DELETE') return http.Response('', 204);
    return switch (path) {
      'rule_layout' => jsonAnswer({'data': layout}),
      'rule_runs' => jsonAnswer({'data': runs}),
      'rule_options' => jsonAnswer({'data': ruleOptionsJson}),
      'rules/confirm_all' => jsonAnswer({
          'data': {'rules_count': 2, 'match_count': 7, 'ai_estimate': null},
        }),
      _ when path.endsWith('/confirm') => jsonAnswer({
          'data': {
            ...rulePreviewJson,
            'active_rules_above_count': 1,
            'ai_estimate': {'model': 'm', 'cost_usd': '0.0123'},
          },
        }),
      _ when path.endsWith('/activation') => jsonAnswer({'unchanged_rule_ids': <String>[]}),
      _ when path.endsWith('/apply') || path.contains('_all') || path.contains('_cache') =>
        jsonAnswer({'message': 'Queued'}, 202),
      _ when path.startsWith('rule_groups') => jsonAnswer({'id': 'g', 'name': 'n'}),
      _ => jsonAnswer({
          'data': ruleJson('saved', name: 'Saved', active: false),
          'notification_baseline_timed_out': false,
        }),
    };
  }
}
