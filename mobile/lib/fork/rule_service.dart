import 'package:http/http.dart' as http;

import '../services/response_list_parser.dart';
import 'api/fork_api_client.dart';
import 'rule_options.dart';
import 'transaction_rule.dart';

/// What became of a saved rule.
class SavedRule {
  final TransactionRule rule;

  /// It stays off, as its email action would report every transaction it
  /// already matches.
  final bool stayedOff;

  const SavedRule(this.rule, {required this.stayedOff});
}

/// Every method throws [ForkApiException].
class RuleService {
  /// The error code when someone else changed the conditions or actions.
  static const ruleChanged = 'rule_changed';

  static const _rulesPath = '/api/v1/rules';
  static const _layoutPath = '/api/v1/rule_layout';
  static const _groupsPath = '/api/v1/rule_groups';
  static const _runsShown = 100;

  final ForkApiClient _api;

  RuleService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// For [RuleLayout.fromJson].
  Future<Map<String, dynamic>> fetchLayout({required String accessToken}) async =>
      _data(await _api.get(_layoutPath, accessToken: accessToken));

  /// The latest ones, for [RuleRun.fromJson].
  Future<List<Map<String, dynamic>>> fetchRuns({required String accessToken}) async {
    final body = await _api.get(
      '/api/v1/rule_runs',
      accessToken: accessToken,
      query: {'per_page': '$_runsShown'},
    );
    return extractJsonObjectList(body, key: 'data');
  }

  Future<RuleOptions> fetchOptions({required String accessToken}) async =>
      RuleOptions.fromJson(_data(await _api.get('/api/v1/rule_options', accessToken: accessToken)));

  Future<TransactionRule> fetchRule({required String accessToken, required String id}) async =>
      TransactionRule.fromJson(_data(await _api.get(_rulePath(id), accessToken: accessToken)));

  /// Creates a rule without an [id]. Otherwise only what is in [definition]
  /// changes.
  Future<SavedRule> save({
    required String accessToken,
    required String? id,
    required Map<String, dynamic> definition,
  }) async {
    final body = {'rule': definition};
    final answer = id == null
        ? await _api.post(_rulesPath, accessToken: accessToken, body: body)
        : await _api.patch(_rulePath(id), accessToken: accessToken, body: body);
    return SavedRule(
      TransactionRule.fromJson(_data(answer)),
      stayedOff: answer is Map && answer['notification_baseline_timed_out'] == true,
    );
  }

  Future<void> delete({required String accessToken, required String id}) =>
      _api.delete(_rulePath(id), accessToken: accessToken);

  Future<void> deleteAll({required String accessToken}) =>
      _api.delete('$_rulesPath/destroy_all', accessToken: accessToken);

  /// [keys] has to name every item of the list.
  Future<void> saveOrder({required String accessToken, required List<String> keys}) =>
      _api.patch(_layoutPath, accessToken: accessToken, body: {'items': keys});

  Future<void> createGroup({required String accessToken, required String name}) => _api.post(
        _groupsPath,
        accessToken: accessToken,
        body: {
          'rule_group': {'name': name},
        },
      );

  Future<void> renameGroup({
    required String accessToken,
    required String id,
    required String name,
  }) =>
      _api.patch(
        _groupPath(id),
        accessToken: accessToken,
        body: {
          'rule_group': {'name': name},
        },
      );

  Future<void> deleteGroup({required String accessToken, required String id}) =>
      _api.delete(_groupPath(id), accessToken: accessToken);

  /// [ruleIds] has to name every rule of the group.
  Future<void> saveGroupOrder({
    required String accessToken,
    required String id,
    required List<String> ruleIds,
  }) =>
      _api.patch(
        '${_groupPath(id)}/reorder',
        accessToken: accessToken,
        body: {'rule_ids': ruleIds},
      );

  /// Completes with how many rules could not be switched.
  Future<int> switchGroup({
    required String accessToken,
    required String id,
    required bool active,
  }) async {
    final answer = await _api.patch(
      '${_groupPath(id)}/activation',
      accessToken: accessToken,
      body: {'active': active},
    );
    final unchanged = answer is Map ? answer['unchanged_rule_ids'] : null;
    return unchanged is List ? unchanged.length : 0;
  }

  /// What the rule would match with [definition], which is not saved.
  Future<RulePreview> preview({
    required String accessToken,
    required String? id,
    required Map<String, dynamic> definition,
  }) async {
    final path = id == null ? '$_rulesPath/preview' : '${_rulePath(id)}/preview';
    final answer = await _api.post(path, accessToken: accessToken, body: {'rule': definition});
    return RulePreview.fromJson(_data(answer));
  }

  Future<RulePreview> previewRun({required String accessToken, required String id}) async =>
      RulePreview.fromJson(
        _data(await _api.get('${_rulePath(id)}/confirm', accessToken: accessToken)),
      );

  Future<RulePreview> previewRunOfAll({required String accessToken}) async =>
      RulePreview.fromJson(
        _data(await _api.get('$_rulesPath/confirm_all', accessToken: accessToken)),
      );

  /// Also switches the rule on.
  Future<void> run({required String accessToken, required String id}) =>
      _api.post('${_rulePath(id)}/apply', accessToken: accessToken);

  Future<void> runAll({required String accessToken}) =>
      _api.post('$_rulesPath/apply_all', accessToken: accessToken);

  Future<void> clearAiCache({required String accessToken}) =>
      _api.post('$_rulesPath/clear_ai_cache', accessToken: accessToken);

  static String _rulePath(String id) => '$_rulesPath/${Uri.encodeComponent(id)}';

  static String _groupPath(String id) => '$_groupsPath/${Uri.encodeComponent(id)}';

  static Map<String, dynamic> _data(Object? answer) {
    final data = answer is Map ? answer['data'] : null;
    if (data is! Map) throw const ForkApiException(200);
    return data.cast<String, dynamic>();
  }
}
