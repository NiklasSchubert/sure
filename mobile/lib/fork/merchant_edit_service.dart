import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';
import 'managed_merchant.dart';

/// What the merchant form saves.
class MerchantDraft {
  final String name;

  /// Null leaves the choice to the server.
  final String? color;

  /// Empty for none.
  final String websiteUrl;

  const MerchantDraft({required this.name, required this.color, required this.websiteUrl});

  Map<String, dynamic> toJson() => {
        'name': name,
        if (color != null) 'color': color,
        'website_url': websiteUrl,
      };

  /// The fields that differ from [merchant]. Sending an unchanged one could
  /// overwrite it on the merchant that already has the new name.
  Map<String, dynamic> changesTo(ManagedMerchant merchant) => {
        if (name != merchant.name) 'name': name,
        if (color != null && color != merchant.color) 'color': color,
        if (websiteUrl != (merchant.websiteUrl ?? '')) 'website_url': websiteUrl,
      };
}

class MerchantEditService {
  static const _path = '/api/v1/merchants';

  final ForkApiClient _api;

  MerchantEditService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// @throws [ForkApiException]
  Future<List<ManagedMerchant>> fetchAll({required String accessToken}) async {
    final all = await _api.getAllPages(_path, accessToken: accessToken, key: 'merchants');
    return all.map(ManagedMerchant.fromJson).where((merchant) => merchant.id.isNotEmpty).toList();
  }

  /// @throws [ForkApiException]
  Future<ManagedMerchant> create({
    required String accessToken,
    required MerchantDraft draft,
  }) async {
    final created = await _api.post(
      _path,
      accessToken: accessToken,
      body: {'merchant': draft.toJson()},
    );
    return _parse(created);
  }

  /// [changes] must not be empty. Changing a merchant from a provider returns the family's own copy, which
  /// has another id.
  ///
  /// @throws [ForkApiException]
  Future<ManagedMerchant> update({
    required String accessToken,
    required String id,
    required Map<String, dynamic> changes,
  }) async {
    final updated = await _api.patch(
      _pathOf(id),
      accessToken: accessToken,
      body: {'merchant': changes},
    );
    return _parse(updated);
  }

  /// @throws [ForkApiException]
  Future<void> delete({required String accessToken, required String id}) async {
    await _api.delete(_pathOf(id), accessToken: accessToken);
  }

  /// Returns the target.
  ///
  /// @throws [ForkApiException]
  Future<ManagedMerchant> merge({
    required String accessToken,
    required String targetId,
    required List<String> sourceIds,
  }) async {
    final target = await _api.post(
      '$_path/merge',
      accessToken: accessToken,
      body: {'target_id': targetId, 'source_ids': sourceIds},
    );
    return _parse(target);
  }

  /// How many transactions with the merchant the user can see. Null when the
  /// server does not say.
  Future<int?> countTransactions({required String accessToken, required String id}) async {
    try {
      final page = await _api.get(
        '/api/v1/transactions',
        accessToken: accessToken,
        query: {'merchant_id': id, 'per_page': '1'},
      );
      final pagination = page is Map ? page['pagination'] : null;
      final total = pagination is Map ? pagination['total_count'] : null;
      return total is int ? total : null;
    } on ForkApiException {
      return null;
    }
  }

  static String _pathOf(String id) => '$_path/${Uri.encodeComponent(id)}';

  static ManagedMerchant _parse(Object? body) {
    if (body is! Map) throw const ForkApiException(200);
    return ManagedMerchant.fromJson(body.cast<String, dynamic>());
  }
}
