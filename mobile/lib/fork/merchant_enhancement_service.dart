import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';

/// What AI could add to the merchants that came from a bank.
typedef MerchantEnhancement = ({bool isAvailable, bool isRunning, int merchantCount});

class MerchantEnhancementService {
  static const _path = '/api/v1/merchants/enhancement';

  final ForkApiClient _api;

  MerchantEnhancementService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// Null when the server does not say, as an older one.
  Future<MerchantEnhancement?> fetch({required String accessToken}) async {
    try {
      final body = await _api.get(_path, accessToken: accessToken);
      final merchantCount = body is Map ? body['enhanceable_count'] : null;
      if (body is! Map || merchantCount is! int) return null;
      return (
        isAvailable: body['available'] == true,
        isRunning: body['running'] == true,
        merchantCount: merchantCount,
      );
    } on ForkApiException {
      return null;
    }
  }

  /// @throws [ForkApiException]
  Future<void> start({required String accessToken}) async {
    await _api.post(_path, accessToken: accessToken);
  }
}
