import 'package:shared_preferences/shared_preferences.dart';

import '../models/auth_tokens.dart';
import '../services/api_config.dart';
import '../services/auth_service.dart';
import '../services/device_service.dart';
import '../services/log_service.dart';

const tokenRefreshSinceKey = 'fork.token_refresh_since';

// Longer than the request may take; a killed refresh leaves its mark behind
const _maxRefreshDuration = Duration(seconds: 35);
const _refreshPollInterval = Duration(milliseconds: 200);

/// Whether a session is stored at all. A refresh can fail without one being
/// gone, e.g. offline.
Future<bool> hasStoredSession({AuthService? authService}) async {
  final auth = authService ?? AuthService();
  if (await auth.getStoredAuthMode() == 'api_key') {
    return await auth.getStoredApiKey() != null;
  }
  return await auth.getStoredTokens() != null;
}

/// Whether nobody has signed out, or in, since [refreshToken] was read.
Future<bool> isStoredRefreshToken(String refreshToken, {AuthService? authService}) async {
  final stored = await (authService ?? AuthService()).getStoredTokens();
  return stored?.refreshToken == refreshToken;
}

/// Whether [accessToken] still belongs to the stored session.
Future<bool> isStoredAccessToken(String accessToken, {AuthService? authService}) async {
  final auth = authService ?? AuthService();
  if (await auth.getStoredAuthMode() == 'api_key') {
    return await auth.getStoredApiKey() == accessToken;
  }
  return (await auth.getStoredTokens())?.accessToken == accessToken;
}

/// Runs [refresh] once the app or its background work, whichever is the other,
/// has finished refreshing: the server takes a refresh token only once. So
/// [refresh] has to read the stored tokens itself.
Future<T> refreshAlone<T>(Future<T> Function() refresh) async {
  final SharedPreferences prefs;
  try {
    prefs = await SharedPreferences.getInstance();
    while (await _isRefreshingElsewhere(prefs)) {
      await Future<void>.delayed(_refreshPollInterval);
    }
    await prefs.setInt(tokenRefreshSinceKey, DateTime.now().millisecondsSinceEpoch);
  } catch (e) {
    LogService.instance.warning('TokenRefresh', 'Could not mark a refresh: ${e.runtimeType}');
    return refresh();
  }

  try {
    return await refresh();
  } finally {
    await prefs.remove(tokenRefreshSinceKey);
  }
}

Future<bool> _isRefreshingElsewhere(SharedPreferences prefs) async {
  // Written by the other isolate after this one cached it
  await prefs.reload();
  final since = prefs.getInt(tokenRefreshSinceKey);
  if (since == null) return false;

  final age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(since));
  return !age.isNegative && age < _maxRefreshDuration;
}

/// An access token for work that runs while the app is closed, from the
/// stored session. Refreshing saves the rotated tokens where the app reads
/// them; a failed refresh leaves the session for the app to deal with, so
/// background work never signs the user out.
Future<String?> backgroundAccessToken({
  AuthService? authService,
  DeviceService? deviceService,
}) async {
  final auth = authService ?? AuthService();

  if (await auth.getStoredAuthMode() == 'api_key') {
    final apiKey = await auth.getStoredApiKey();
    if (apiKey != null) ApiConfig.setApiKeyAuth(apiKey);
    return apiKey;
  }

  final tokens = await auth.getStoredTokens();
  if (tokens == null) return null;
  if (!tokens.isExpired) return tokens.accessToken;
  return refreshAlone(() => _refresh(auth, deviceService ?? DeviceService()));
}

Future<String?> _refresh(AuthService auth, DeviceService deviceService) async {
  final tokens = await auth.getStoredTokens();
  if (tokens == null) return null;
  if (!tokens.isExpired) return tokens.accessToken;

  final deviceInfo = await deviceService.getDeviceInfo();
  final result = await auth.refreshToken(
    refreshToken: tokens.refreshToken,
    deviceInfo: deviceInfo,
    isStillWanted: () => isStoredRefreshToken(tokens.refreshToken, authService: auth),
  );
  final refreshed = result['tokens'];
  return refreshed is AuthTokens ? refreshed.accessToken : null;
}
