import 'package:http/http.dart' as http;

import '../models/account.dart';
import 'account_recalculation.dart';
import 'api/fork_api_client.dart';
import 'app_language.dart';
import 'managed_account.dart';
import 'phone_files.dart';

/// What can be done to an account at a tap.
enum AccountAction {
  enable('enable'),
  disable('disable'),
  setDefault('set_default'),
  removeDefault('remove_default'),
  unlink('unlink');

  final String path;

  const AccountAction(this.path);
}

typedef StoredAccountOrder = ({bool isManual, List<String> accountIds});

/// Creates, changes and deletes accounts. The writes throw
/// [UnconfirmedWriteException] when nobody knows whether they were carried out,
/// and everything else [ForkApiException].
class AccountManageService {
  static const maxLogoBytes = 1024 * 1024;
  static const _accountsPath = '/api/v1/accounts';
  static const _orderPath = '/api/v1/account_order';
  static const _listedStatuses = {'active', 'draft', 'disabled'};

  /// By the endings of the files.
  static http.MediaType? _logoTypeOf(PickedFile picked) => switch (picked.extension) {
        '.png' => http.MediaType('image', 'png'),
        '.jpg' || '.jpeg' => http.MediaType('image', 'jpeg'),
        '.gif' => http.MediaType('image', 'gif'),
        '.webp' => http.MediaType('image', 'webp'),
        '.ico' => http.MediaType('image', 'x-icon'),
        _ => null,
      };

  static bool canBeLogo(PickedFile picked) => _logoTypeOf(picked) != null;

  final ForkApiClient _api;

  AccountManageService({http.Client? client}) : _api = ForkApiClient(client: client);

  Future<AccountFormOptions> fetchFormOptions({required String accessToken}) async =>
      AccountFormOptions.fromJson(_object(await _api.get(
        '/api/v1/account_form',
        accessToken: accessToken,
        query: {'locale': appLocale.languageCode},
      )));

  /// Also the disabled ones.
  Future<List<Account>> fetchAll({required String accessToken}) async {
    final all = await _api.getAllPages(
      _accountsPath,
      accessToken: accessToken,
      key: 'accounts',
      query: const {'include_disabled': 'true'},
    );
    return all
        .map(Account.fromJson)
        .where((account) => _listedStatuses.contains(account.status))
        .toList();
  }

  Future<ManagedAccount> fetch({required String accessToken, required String id}) async =>
      _account(await _api.get('${_pathOf(id)}/details', accessToken: accessToken));

  Future<ManagedAccount> create({
    required String accessToken,
    required Map<String, dynamic> fields,
  }) async =>
      _account(await _confirmed(
        () => _api.post(_accountsPath, accessToken: accessToken, body: {'account': fields}),
      ));

  Future<ManagedAccount> update({
    required String accessToken,
    required String id,
    required Map<String, dynamic> changes,
  }) async =>
      _account(await _confirmed(
        () => _api.patch(_pathOf(id), accessToken: accessToken, body: {'account': changes}),
      ));

  Future<void> delete({required String accessToken, required String id}) =>
      _confirmed(() => _api.delete(_pathOf(id), accessToken: accessToken));

  Future<ManagedAccount> run(
    AccountAction action, {
    required String accessToken,
    required String id,
  }) async =>
      _account(await _confirmed(
        () => _api.post('${_pathOf(id)}/${action.path}', accessToken: accessToken),
      ));

  /// Gives all transactions the [status] and returns how many changed.
  Future<int> reconcileAll({
    required String accessToken,
    required String id,
    required String status,
  }) async {
    final answer = await _confirmed(() => _api.post(
          '${_pathOf(id)}/reconcile_all',
          accessToken: accessToken,
          body: {'reconciled_status': status},
        ));
    final updated = _object(answer)['updated'];
    return updated is int ? updated : 0;
  }

  Future<AccountSharing> fetchSharing({required String accessToken, required String id}) async =>
      AccountSharing.fromJson(
        _object(await _api.get('${_pathOf(id)}/sharing', accessToken: accessToken)),
      );

  /// [permissions] has everyone the owner can share with, null for those who
  /// may not see the account.
  Future<AccountSharing> share({
    required String accessToken,
    required String id,
    required Map<String, String?> permissions,
  }) async =>
      AccountSharing.fromJson(_object(await _confirmed(() => _api.patch(
            '${_pathOf(id)}/sharing',
            accessToken: accessToken,
            body: {
              'members': [
                for (final MapEntry(key: userId, value: permission) in permissions.entries)
                  {
                    'user_id': userId,
                    'shared': permission != null,
                    if (permission != null) 'permission': permission,
                  },
              ],
            },
          ))));

  Future<AccountSharing> includeInFinances({
    required String accessToken,
    required String id,
    required bool isIncluded,
  }) async =>
      AccountSharing.fromJson(_object(await _confirmed(() => _api.patch(
            '${_pathOf(id)}/sharing/finance_inclusion',
            accessToken: accessToken,
            body: {'include_in_finances': isIncluded},
          ))));

  Future<List<LogoCandidate>> fetchLogos({required String accessToken, required String id}) async {
    final answer = _object(
      await _api.get('${_pathOf(id)}/logo/candidates', accessToken: accessToken),
    );
    final candidates = answer['candidates'];
    if (candidates is! List) throw const ForkApiException(200);
    return [
      for (final candidate in candidates.whereType<Map>())
        LogoCandidate.fromJson(candidate.cast<String, dynamic>()),
    ];
  }

  Future<ManagedAccount> chooseLogo({
    required String accessToken,
    required String id,
    required String choice,
  }) async =>
      _account(await _confirmed(
        () => _api.post(_logoPath(id), accessToken: accessToken, body: {'choice': choice}),
      ));

  Future<ManagedAccount> uploadLogo({
    required String accessToken,
    required String id,
    required PickedFile picked,
  }) async =>
      _account(await _confirmed(() => _api.upload(
            _logoPath(id),
            accessToken: accessToken,
            file: picked.file,
            filename: picked.name,
            contentType: _logoTypeOf(picked),
          )));

  Future<ManagedAccount> removeLogo({required String accessToken, required String id}) async =>
      _account(await _confirmed(() => _api.delete(_logoPath(id), accessToken: accessToken)));

  Future<StoredAccountOrder> fetchOrder({required String accessToken}) async =>
      _order(await _api.get(_orderPath, accessToken: accessToken));

  /// [accountIds] are those of one type.
  Future<StoredAccountOrder> saveOrder({
    required String accessToken,
    required String accountType,
    required List<String> accountIds,
  }) async =>
      _order(await _confirmed(() => _api.patch(
            _orderPath,
            accessToken: accessToken,
            body: {'account_type': accountType, 'account_ids': accountIds},
          )));

  static String _pathOf(String id) => '$_accountsPath/${Uri.encodeComponent(id)}';

  static String _logoPath(String id) => '${_pathOf(id)}/logo';

  static Future<T> _confirmed<T>(Future<T> Function() write) async {
    try {
      return await write();
    } on ForkApiException catch (e) {
      // Whoever deletes later is told so with this code, and nothing was changed
      final isRefused = e.errorCode == 'deletion_failed';
      if (e.mayHaveSucceeded && !isRefused) throw const UnconfirmedWriteException();
      rethrow;
    }
  }

  static Map<String, dynamic> _object(Object? body) {
    if (body is! Map) throw const ForkApiException(200);
    return body.cast<String, dynamic>();
  }

  static ManagedAccount _account(Object? body) => ManagedAccount.fromJson(_object(body));

  static StoredAccountOrder _order(Object? body) {
    final order = _object(body);
    final idsByType = order['account_ids'];
    return (
      isManual: order['manual'] == true,
      accountIds: [
        if (idsByType is Map)
          for (final ids in idsByType.values.whereType<List>()) ...ids.cast<String>(),
      ],
    );
  }
}
