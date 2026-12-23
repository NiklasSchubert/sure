import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/background_access_token.dart';
import 'package:sure_mobile/models/auth_tokens.dart';
import 'package:sure_mobile/services/auth_service.dart';
import 'package:sure_mobile/services/device_service.dart';

class _FakeAuthService implements AuthService {
  _FakeAuthService({this.authMode, this.apiKey, this.tokens, this.refreshed});

  final String? authMode;
  final String? apiKey;
  final AuthTokens? tokens;
  final AuthTokens? refreshed;
  final List<String> refreshedWith = [];

  @override
  Future<String?> getStoredAuthMode() async => authMode;

  @override
  Future<String?> getStoredApiKey() async => apiKey;

  @override
  Future<AuthTokens?> getStoredTokens() async => tokens;

  @override
  Future<Map<String, dynamic>> refreshToken({
    required String refreshToken,
    required Map<String, String> deviceInfo,
    Future<bool> Function()? isStillWanted,
  }) async {
    refreshedWith.add(refreshToken);
    final next = refreshed;
    return next == null ? {'success': false} : {'success': true, 'tokens': next};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDeviceService implements DeviceService {
  @override
  Future<Map<String, String>> getDeviceInfo() async => {'device_id': 'phone'};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AuthTokens _tokens(String name, {required bool expired}) {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return AuthTokens(
    accessToken: 'access-$name',
    refreshToken: 'refresh-$name',
    tokenType: 'Bearer',
    expiresIn: 3600,
    createdAt: expired ? now - 7200 : now,
  );
}

void main() {
  Future<String?> tokenFrom(_FakeAuthService auth) =>
      backgroundAccessToken(authService: auth, deviceService: _FakeDeviceService());

  test('uses a stored API key as it is', () async {
    final auth = _FakeAuthService(authMode: 'api_key', apiKey: 'key-1');

    expect(await tokenFrom(auth), 'key-1');
  });

  test('uses a stored token until it expires', () async {
    final auth = _FakeAuthService(tokens: _tokens('old', expired: false));

    expect(await tokenFrom(auth), 'access-old');
    expect(auth.refreshedWith, isEmpty);
  });

  test('refreshes an expired token', () async {
    final auth = _FakeAuthService(
      tokens: _tokens('old', expired: true),
      refreshed: _tokens('new', expired: false),
    );

    expect(await tokenFrom(auth), 'access-new');
    expect(auth.refreshedWith, ['refresh-old']);
  });

  test('tells a stored session from none, whatever its state', () async {
    Future<bool> stored(_FakeAuthService auth) => hasStoredSession(authService: auth);

    expect(await stored(_FakeAuthService()), isFalse);
    expect(await stored(_FakeAuthService(authMode: 'api_key')), isFalse);
    expect(await stored(_FakeAuthService(authMode: 'api_key', apiKey: 'key-1')), isTrue);
    expect(await stored(_FakeAuthService(tokens: _tokens('old', expired: true))), isTrue);
  });

  test('gives up without a session or when the refresh fails', () async {
    expect(await tokenFrom(_FakeAuthService()), isNull);
    expect(await tokenFrom(_FakeAuthService(tokens: _tokens('old', expired: true))), isNull);
  });
}
