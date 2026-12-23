import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sure_mobile/models/sso_provider.dart';
import 'package:sure_mobile/models/user.dart';
import 'package:sure_mobile/providers/auth_provider.dart';

/// Answers each request once the test completes it. The completers are created
/// in the test, as only its own zone completes them in fake time.
class PendingAuthProvider extends ChangeNotifier implements AuthProvider {
  final List<String> calls = [];
  late final signOut = Completer<void>();
  late Completer<String?> answer;

  @override
  bool isLoading = false;
  @override
  String? errorMessage;
  @override
  User? get user => null;
  @override
  bool get showMfaInput => false;

  Future<bool> _request(String call) async {
    calls.add(call);
    answer = Completer();
    errorMessage = null;
    isLoading = true;
    notifyListeners();
    errorMessage = await answer.future;
    isLoading = false;
    notifyListeners();
    return errorMessage == null;
  }

  @override
  Future<String?> getValidAccessToken() async => 'token';

  @override
  Future<void> logout() {
    calls.add('sign out');
    return signOut.future;
  }

  @override
  Future<bool> enableAi() => _request('enable AI');

  @override
  Future<bool> loginWithApiKey({required String apiKey}) => _request('API key $apiKey');

  @override
  Future<bool> login({required String email, required String password, String? otpCode}) =>
      _request('password');

  @override
  Future<void> startSsoLogin(String provider) => _request('SSO $provider');

  @override
  Future<List<SsoProvider>?> fetchSsoProviders() async => const [
        SsoProvider(name: 'authentik', strategy: 'openid_connect', label: 'Authentik'),
        SsoProvider(name: 'other', strategy: 'openid_connect', label: 'Other'),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
