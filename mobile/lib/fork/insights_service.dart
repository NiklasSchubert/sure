import 'package:http/http.dart' as http;

import '../services/response_list_parser.dart';
import 'api/fork_api_client.dart';

/// Why the server does not serve insights at all.
enum InsightsUnavailable {
  previewFeaturesOff,
  unsupportedByServer;

  static InsightsUnavailable? from(ForkApiException error) {
    if (error.errorCode == 'feature_disabled') return previewFeaturesOff;
    return InsightsService.lacksEndpoint(error) ? unsupportedByServer : null;
  }
}

/// Every method throws [ForkApiException].
class InsightsService {
  static const _path = '/api/v1/insights';

  final ForkApiClient _api;

  InsightsService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// In the order to show them, most important first.
  Future<List<Map<String, dynamic>>> fetchAll({required String accessToken}) async {
    return extractJsonObjectList(await _api.get(_path, accessToken: accessToken), key: 'insights');
  }

  Future<void> acknowledge({required String accessToken, required String id}) async {
    await _api.patch('$_path/${Uri.encodeComponent(id)}/acknowledge', accessToken: accessToken);
  }

  Future<void> unacknowledge({required String accessToken, required String id}) async {
    await _api.patch('$_path/${Uri.encodeComponent(id)}/unacknowledge', accessToken: accessToken);
  }

  /// Only queues the generation; the list changes once the server has run it.
  Future<void> generate({required String accessToken}) async {
    await _api.post('$_path/refresh', accessToken: accessToken);
  }

  /// The endpoints name a missing insight, while a missing route answers
  /// without that code.
  static bool lacksEndpoint(ForkApiException error) =>
      error.statusCode == 404 && error.errorCode != 'record_not_found';
}
