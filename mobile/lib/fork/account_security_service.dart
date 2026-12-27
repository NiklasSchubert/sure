import 'package:http/http.dart' as http;

import '../models/auth_tokens.dart';
import 'api/fork_api_client.dart';

class SsoIdentity {
  final String id;
  final String name;
  final String? email;
  final DateTime? lastUsedAt;

  const SsoIdentity({
    required this.id,
    required this.name,
    required this.email,
    required this.lastUsedAt,
  });

  factory SsoIdentity.fromJson(Map<String, dynamic> json) => SsoIdentity(
        id: json['id'] as String,
        name: json['name'] as String,
        email: json['email'] as String?,
        lastUsedAt: DateTime.tryParse(json['last_used_at'] as String? ?? '')?.toLocal(),
      );
}

/// How the user signs in.
class AccountSecurity {
  final bool hasPassword;
  final bool isPasswordChangeable;
  final bool hasTwoFactor;
  final bool isTwoFactorAvailable;
  final List<SsoIdentity> ssoIdentities;
  final bool isSsoDisconnectable;

  const AccountSecurity({
    required this.hasPassword,
    required this.isPasswordChangeable,
    required this.hasTwoFactor,
    required this.isTwoFactorAvailable,
    required this.ssoIdentities,
    required this.isSsoDisconnectable,
  });

  factory AccountSecurity.fromJson(Map<String, dynamic> json) => AccountSecurity(
        hasPassword: json['has_password'] as bool,
        isPasswordChangeable: json['password_changeable'] as bool,
        hasTwoFactor: json['two_factor_enabled'] as bool,
        isTwoFactorAvailable: json['two_factor_available'] as bool,
        ssoIdentities: [
          for (final identity in json['sso_identities'] as List<dynamic>)
            SsoIdentity.fromJson(identity as Map<String, dynamic>),
        ],
        isSsoDisconnectable: json['sso_disconnectable'] as bool,
      );
}

/// What an authenticator app needs. Takes effect once a code from it is confirmed.
class TwoFactorSetup {
  final String secret;
  final Uri otpauthUrl;

  const TwoFactorSetup({required this.secret, required this.otpauthUrl});
}

/// Every method throws [ForkApiException].
class AccountSecurityService {
  static const _userPath = '/api/v1/users/me';
  static const _twoFactorPath = '$_userPath/two_factor';

  final ForkApiClient _api;

  AccountSecurityService({http.Client? client}) : _api = ForkApiClient(client: client);

  Future<AccountSecurity> fetch({required String accessToken}) async => _read(
        await _api.get('$_userPath/security', accessToken: accessToken),
        AccountSecurity.fromJson,
      );

  /// Ends every sign-in of the user, also the one of [accessToken]. Go on with the
  /// tokens it returns.
  Future<AuthTokens> changePassword({
    required String accessToken,
    required String currentPassword,
    required String newPassword,
    required String confirmation,
  }) async =>
      _read(
        await _api.patch('$_userPath/password', accessToken: accessToken, body: {
          'current_password': currentPassword,
          'password': newPassword,
          'password_confirmation': confirmation,
        }),
        AuthTokens.fromJson,
      );

  Future<TwoFactorSetup> setUpTwoFactor({required String accessToken}) async => _read(
        await _api.post('$_twoFactorPath/setup', accessToken: accessToken),
        (json) => TwoFactorSetup(
          secret: json['secret'] as String,
          otpauthUrl: Uri.parse(json['otpauth_url'] as String),
        ),
      );

  /// Returns the backup codes, which the server shows only this once.
  Future<List<String>> confirmTwoFactor({
    required String accessToken,
    required String password,
    required String code,
  }) async =>
      _read(
        await _api.post(
          '$_twoFactorPath/confirm',
          accessToken: accessToken,
          body: {'password': password, 'code': code},
        ),
        (json) => (json['backup_codes'] as List<dynamic>).cast<String>().toList(),
      );

  Future<void> turnOffTwoFactor({required String accessToken, required String password}) =>
      _api.post(
        '$_twoFactorPath/disable',
        accessToken: accessToken,
        body: {'password': password},
      );

  Future<void> disconnectSso({required String accessToken, required String identityId}) =>
      _api.delete(
        '$_userPath/sso_identities/${Uri.encodeComponent(identityId)}',
        accessToken: accessToken,
      );

  static T _read<T>(Object? body, T Function(Map<String, dynamic> json) parse) {
    if (body is! Map<String, dynamic>) throw const ForkApiException(200);
    try {
      return parse(body);
    } on TypeError {
      throw const ForkApiException(200);
    } on FormatException {
      throw const ForkApiException(200);
    }
  }
}
