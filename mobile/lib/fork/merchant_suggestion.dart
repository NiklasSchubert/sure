import 'package:http/http.dart' as http;

import '../services/response_list_parser.dart';
import 'api/fork_api_client.dart';
import 'managed_merchant.dart';

/// Two merchants that are probably the same.
class MerchantSuggestion {
  final ManagedMerchant merchant;

  /// What [merchant] would be merged into.
  final ManagedMerchant target;

  /// Whether both probably stand for the same known brand. Otherwise their names
  /// only look alike.
  final bool isBrand;
  final int transactionsCount;

  const MerchantSuggestion({
    required this.merchant,
    required this.target,
    required this.isBrand,
    required this.transactionsCount,
  });

  factory MerchantSuggestion.fromJson(Map<String, dynamic> json) {
    final count = json['transactions_count'];
    return MerchantSuggestion(
      merchant: _merchant(json['merchant']),
      target: _merchant(json['target']),
      isBrand: json['brand'] != null,
      transactionsCount: count is int ? count : 0,
    );
  }

  static ManagedMerchant _merchant(Object? json) {
    if (json is! Map) throw const ForkApiException(200);
    return ManagedMerchant.fromJson(json.cast<String, dynamic>());
  }
}

/// [totalCount] can be more than the server lists at once.
typedef MerchantSuggestions = ({List<MerchantSuggestion> suggestions, int totalCount});

/// Every method throws [ForkApiException].
class MerchantSuggestionService {
  static const _path = '/api/v1/merchant_suggestions';

  final ForkApiClient _api;

  MerchantSuggestionService({http.Client? client}) : _api = ForkApiClient(client: client);

  Future<MerchantSuggestions> fetchAll({required String accessToken}) async {
    final body = await _api.get(_path, accessToken: accessToken);
    if (body is! Map<String, dynamic>) throw const ForkApiException(200);
    final suggestions = [
      for (final json in extractJsonObjectList(body, key: 'merchant_suggestions'))
        MerchantSuggestion.fromJson(json),
    ];
    final totalCount = body['total_count'];
    return (
      suggestions: suggestions,
      totalCount: totalCount is int ? totalCount : suggestions.length,
    );
  }

  /// Returns the merchant that stays. A [target] other than the suggested one
  /// also declines the suggested one.
  Future<ManagedMerchant> merge({
    required String accessToken,
    required MerchantSuggestion suggestion,
    required ManagedMerchant target,
  }) async {
    final body = await _api.post(
      '$_path/merge',
      accessToken: accessToken,
      body: {..._answer(suggestion), 'target_id': target.id},
    );
    if (body is! Map<String, dynamic>) throw const ForkApiException(200);
    return ManagedMerchant.fromJson(body);
  }

  Future<void> reject({required String accessToken, required MerchantSuggestion suggestion}) =>
      _api.post('$_path/reject', accessToken: accessToken, body: _answer(suggestion));

  static Map<String, dynamic> _answer(MerchantSuggestion suggestion) => {
        'merchant_id': suggestion.merchant.id,
        'suggested_id': suggestion.target.id,
      };
}
