import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';
import 'app_language.dart';
import 'phone_files.dart';

/// Every method throws [ForkApiException] and returns the answer as it came, for
/// the classes in `account_settings.dart`.
class AccountSettingsService {
  static const maxPictureMegabytes = 10;
  static const _userPath = '/api/v1/users/me';
  static const _householdPath = '/api/v1/family_settings';
  static const _sharesPath = '/api/v1/budget_shares';

  final ForkApiClient _api;

  AccountSettingsService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// Null for a file the server would refuse.
  static http.MediaType? pictureType(PickedFile picked) => switch (picked.extension) {
        '.png' => http.MediaType('image', 'png'),
        '.jpg' || '.jpeg' => http.MediaType('image', 'jpeg'),
        _ => null,
      };

  Future<Map<String, dynamic>> fetchUser({required String accessToken}) async =>
      _object(await _api.get(_userPath, accessToken: accessToken));

  Future<Map<String, dynamic>> updateUser({
    required String accessToken,
    required Map<String, dynamic> changes,
  }) async =>
      _object(await _api.patch(_userPath, accessToken: accessToken, body: {'user': changes}));

  /// The address stays the same until the link sent to [email] was opened, unless
  /// the server asks for no confirmation.
  Future<Map<String, dynamic>> changeEmail({
    required String accessToken,
    required String email,
  }) async =>
      _object(await _api.post(
        '$_userPath/email_change',
        accessToken: accessToken,
        body: {'email': email},
      ));

  Future<Map<String, dynamic>> resendEmailConfirmation({required String accessToken}) async =>
      _object(await _api.post('$_userPath/email_change/resend', accessToken: accessToken));

  Future<Map<String, dynamic>> uploadPicture({
    required String accessToken,
    required PickedFile picked,
  }) async =>
      _object(await _api.upload(
        '$_userPath/picture',
        accessToken: accessToken,
        file: picked.file,
        filename: picked.name,
        contentType: pictureType(picked),
      ));

  Future<Map<String, dynamic>> removePicture({required String accessToken}) async =>
      _object(await _api.delete('$_userPath/picture', accessToken: accessToken));

  Future<Map<String, dynamic>> fetchHousehold({required String accessToken}) async =>
      _object(await _api.get(_householdPath, accessToken: accessToken));

  Future<Map<String, dynamic>> updateHousehold({
    required String accessToken,
    required Map<String, dynamic> changes,
  }) async =>
      _object(await _api.patch(_householdPath, accessToken: accessToken, body: {'family': changes}));

  Future<Map<String, dynamic>> fetchChoices({required String accessToken}) async =>
      _object(await _api.get(
        '/api/v1/setting_choices',
        accessToken: accessToken,
        query: {'locale': appLocale.languageCode},
      ));

  Future<List<Map<String, dynamic>>> fetchBudgetShares({required String accessToken}) =>
      _api.getAllPages(_sharesPath, accessToken: accessToken, key: 'budget_shares');

  /// Null as [permission] takes the access away.
  Future<Map<String, dynamic>> shareBudget({
    required String accessToken,
    required String memberId,
    required String? permission,
  }) async =>
      _object(await _api.patch(
        '$_sharesPath/${Uri.encodeComponent(memberId)}',
        accessToken: accessToken,
        body: {'permission': permission},
      ));

  static Map<String, dynamic> _object(Object? body) {
    if (body is! Map<String, dynamic>) throw const ForkApiException(200);
    return body;
  }
}
