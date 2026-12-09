import '../models/auth_tokens.dart';
import '../services/api_config.dart';
import '../services/auth_service.dart';
import '../services/device_service.dart';

/// Whether a session is stored at all. A refresh can fail without one being
/// gone, e.g. offline.
Future<bool> hasStoredSession({AuthService? authService}) async {
  final auth = authService ?? AuthService();
  if (await auth.getStoredAuthMode() == 'api_key') {
    return await auth.getStoredApiKey() != null;
  }
  return await auth.getStoredTokens() != null;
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

  final deviceInfo = await (deviceService ?? DeviceService()).getDeviceInfo();
  final result = await auth.refreshToken(
    refreshToken: tokens.refreshToken,
    deviceInfo: deviceInfo,
  );
  final refreshed = result['tokens'];
  return refreshed is AuthTokens ? refreshed.accessToken : null;
}
