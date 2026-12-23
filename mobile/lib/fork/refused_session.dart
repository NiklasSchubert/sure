import 'api/fork_api_client.dart';

/// What Sure itself answers when a refresh token is no longer good. A gateway
/// in front of it can send the same status without knowing about the token.
const _refusals = {
  400: 'Refresh token is required',
  401: 'Invalid refresh token',
};

bool isRefreshRefusal(int status, Object? body) =>
    body is Map && _refusals.containsKey(status) && body['error'] == _refusals[status];

/// Asks Sure about the API key the app is signed in with. False when it gives
/// no answer.
Future<bool> isApiKeyRefused(String apiKey) async {
  try {
    await ForkApiClient().get('/api/v1/accounts', accessToken: apiKey, query: {'per_page': '1'});
    return false;
  } on ForkApiException catch (e) {
    return e.isUnauthorized && e.errorCode == 'unauthorized';
  }
}
