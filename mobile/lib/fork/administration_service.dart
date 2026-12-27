import 'package:http/http.dart' as http;

import '../services/api_config.dart';
import '../services/response_list_parser.dart';
import 'administration.dart';
import 'api/fork_api_client.dart';
import 'app_language.dart';

/// What the web's settings offer beyond the user and the household. Every method
/// throws [ForkApiException]. The server words most of the texts, so each request
/// names the language of the app.
class AdministrationService {
  static const _connectionsPath = '/api/v1/provider_connections';
  static const _promptsPath = '/api/v1/ai_prompts';
  static const _classifierPath = '/api/v1/classifier_rules';
  static const _instancePath = '/api/v1/instance_settings';
  static const _inviteCodesPath = '/api/v1/invite_codes';

  /// The page with the accounts and the bank connections behind them.
  static const connectionsPage = '/accounts';

  final ForkApiClient _api;

  AdministrationService({http.Client? client}) : _api = ForkApiClient(client: client);

  static Uri webPage(String path) => Uri.parse('${ApiConfig.baseUrl}$path');

  static Map<String, String> get _language => {'locale': appLocale.languageCode};

  Future<List<WebSettingsPage>> fetchWebPages({required String accessToken}) async {
    final answer = await _get('/api/v1/settings_pages', accessToken);
    return _list(answer, 'settings_pages', WebSettingsPage.fromJson);
  }

  /// Those the web shows to this user. An older server does not tell which these are,
  /// so there only admins, who see all of them, get a list.
  Future<List<BankConnection>> fetchConnections({required String accessToken}) async {
    final all = _list(await _get(_connectionsPath, accessToken), 'data', BankConnection.fromJson);
    final isUntold = all.any((connection) => connection.isVisible == null);
    if (isUntold && !await _isAdmin(accessToken)) throw const ForkApiException(404);
    return [
      for (final connection in all)
        if (connection.isVisible ?? true) connection,
    ];
  }

  Future<bool> _isAdmin(String accessToken) async {
    final household = await _get('/api/v1/family_settings', accessToken);
    return const {'admin', 'super_admin'}.contains(household['role']);
  }

  Future<void> syncConnection({
    required String accessToken,
    required BankConnection connection,
  }) =>
      _api.post(
        '${_pathOf(connection)}/sync',
        accessToken: accessToken,
        body: {'provider_type': connection.type},
      );

  /// Null as [intervalMinutes] leaves the usual sync only.
  Future<void> scheduleConnection({
    required String accessToken,
    required BankConnection connection,
    required int? intervalMinutes,
  }) =>
      _api.patch(
        '${_pathOf(connection)}/sync_schedule',
        accessToken: accessToken,
        body: {'provider_type': connection.type, 'interval_minutes': intervalMinutes},
      );

  Future<void> cancelSync({required String accessToken, required String syncId}) => _api.post(
        '/api/v1/syncs/${Uri.encodeComponent(syncId)}/cancel',
        accessToken: accessToken,
        body: _language,
      );

  Future<AiPrompts> fetchPrompts({required String accessToken}) async =>
      aiPromptsFromJson(await _get(_promptsPath, accessToken));

  /// An empty [text] brings the default back.
  Future<AiPrompt> changePrompt({
    required String accessToken,
    required String key,
    required String text,
  }) async =>
      AiPrompt.fromJson(_object(await _api.patch(
        '$_promptsPath/${Uri.encodeComponent(key)}',
        accessToken: accessToken,
        body: {..._language, 'text': text},
      )));

  Future<List<ClassifierRule>> fetchClassifierRules({required String accessToken}) async =>
      _list(await _get(_classifierPath, accessToken), 'classifier_rules', ClassifierRule.fromJson);

  /// Without [addsMissingRule] the server answers `rule_missing` when the rule was
  /// deleted.
  Future<ClassifierRule> switchClassifierRule({
    required String accessToken,
    required String id,
    required bool isActive,
    bool addsMissingRule = false,
  }) async =>
      ClassifierRule.fromJson(_object(await _api.patch(
        '$_classifierPath/${Uri.encodeComponent(id)}',
        accessToken: accessToken,
        body: {..._language, 'active': isActive, if (addsMissingRule) 'add_missing_rule': true},
      )));

  /// The last [days], counted from today in the time zone of the household.
  Future<AiUsage> fetchAiUsage({
    required String accessToken,
    required int days,
  }) async =>
      AiUsage.fromJson(await _get('/api/v1/ai_usage', accessToken, {'days': '$days'}));

  Future<List<InstanceSettingGroupTitle>> fetchInstanceSettingGroups({
    required String accessToken,
  }) async =>
      _list(await _get(_instancePath, accessToken), 'groups', instanceSettingGroupTitleFromJson);

  Future<InstanceSettingGroup> fetchInstanceSettingGroup({
    required String accessToken,
    required String group,
  }) async =>
      InstanceSettingGroup.fromJson(
        await _get('$_instancePath/${Uri.encodeComponent(group)}', accessToken),
      );

  Future<InstanceSettingChange> changeInstanceSetting({
    required String accessToken,
    required String group,
    required String field,
    required Object value,
  }) async =>
      instanceSettingChangeFromJson(_object(await _api.patch(
        '$_instancePath/${Uri.encodeComponent(group)}',
        accessToken: accessToken,
        body: {
          ..._language,
          'setting': {field: value},
        },
      )));

  Future<InstanceSettingChange> removeSecret({
    required String accessToken,
    required String group,
    required String field,
  }) async =>
      instanceSettingChangeFromJson(_object(await _api.delete(
        '$_instancePath/${Uri.encodeComponent(group)}/secrets/${Uri.encodeComponent(field)}',
        accessToken: accessToken,
        query: _language,
      )));

  Future<InstanceSettingChange> runAction({
    required String accessToken,
    required String group,
    required String action,
  }) async =>
      instanceSettingChangeFromJson(_object(await _api.post(
        '$_instancePath/${Uri.encodeComponent(group)}/actions/${Uri.encodeComponent(action)}',
        accessToken: accessToken,
        body: _language,
      )));

  Future<List<InviteCode>> fetchInviteCodes({required String accessToken}) async =>
      _list(await _get(_inviteCodesPath, accessToken), 'invite_codes', InviteCode.fromJson);

  Future<InviteCode> createInviteCode({required String accessToken}) async =>
      InviteCode.fromJson(_object(await _api.post(_inviteCodesPath, accessToken: accessToken)));

  Future<void> deleteInviteCode({required String accessToken, required String id}) =>
      _api.delete('$_inviteCodesPath/${Uri.encodeComponent(id)}', accessToken: accessToken);

  Future<Map<String, dynamic>> _get(
    String path,
    String accessToken, [
    Map<String, String> query = const {},
  ]) async =>
      _object(await _api.get(path, accessToken: accessToken, query: {..._language, ...query}));

  static String _pathOf(BankConnection connection) =>
      '$_connectionsPath/${Uri.encodeComponent(connection.id)}';

  static List<T> _list<T>(
    Map<String, dynamic> answer,
    String key,
    T Function(Map<String, dynamic> json) fromJson,
  ) =>
      extractJsonObjectList(answer, key: key).map(fromJson).toList();

  static Map<String, dynamic> _object(Object? body) {
    if (body is! Map<String, dynamic>) throw const ForkApiException(200);
    return body;
  }
}
