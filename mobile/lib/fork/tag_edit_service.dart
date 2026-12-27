import 'package:http/http.dart' as http;

import '../models/transaction_tag.dart';
import 'api/fork_api_client.dart';

/// What the tag form saves.
class TagDraft {
  final String name;
  final String color;

  const TagDraft({required this.name, required this.color});

  Map<String, dynamic> toJson() => {'name': name, 'color': color};
}

/// Reads and writes tags; upstream's TagsService only reads them.
class TagEditService {
  static const _path = '/api/v1/tags';

  final ForkApiClient _api;

  TagEditService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// @throws [ForkApiException]
  Future<List<TransactionTag>> fetchAll({required String accessToken}) async {
    final all = await _api.getAllPages(_path, accessToken: accessToken, key: 'tags');
    return all.map(TransactionTag.fromJson).toList();
  }

  /// @throws [ForkApiException]
  Future<TransactionTag> create({required String accessToken, required TagDraft draft}) async {
    final created =
        await _api.post(_path, accessToken: accessToken, body: {'tag': draft.toJson()});
    return _parse(created);
  }

  /// @throws [ForkApiException]
  Future<TransactionTag> update({
    required String accessToken,
    required String id,
    required TagDraft draft,
  }) async {
    final updated =
        await _api.patch(_pathOf(id), accessToken: accessToken, body: {'tag': draft.toJson()});
    return _parse(updated);
  }

  /// @throws [ForkApiException]
  Future<void> delete({required String accessToken, required String id}) async {
    await _api.delete(_pathOf(id), accessToken: accessToken);
  }

  /// Deletes nothing unless there are exactly [count] tags.
  ///
  /// @throws [ForkApiException]
  Future<void> deleteAll({required String accessToken, required int count}) async {
    await _api.delete('$_path/all', accessToken: accessToken, query: {'count': '$count'});
  }

  /// Deletes the tag and gives everything that carries it the other one.
  ///
  /// @throws [ForkApiException]
  Future<void> replace({
    required String accessToken,
    required String id,
    required String replacementId,
  }) async {
    await _api.post(
      '${_pathOf(id)}/replacement',
      accessToken: accessToken,
      body: {'replacement_tag_id': replacementId},
    );
  }

  /// How many transactions with the tag the user can see. Null when the
  /// server does not say.
  Future<int?> countTransactions({required String accessToken, required String id}) async {
    try {
      final page = await _api.get(
        '/api/v1/transactions',
        accessToken: accessToken,
        query: {'tag_ids': id, 'per_page': '1'},
      );
      final pagination = page is Map ? page['pagination'] : null;
      final total = pagination is Map ? pagination['total_count'] : null;
      return total is int ? total : null;
    } on ForkApiException {
      return null;
    }
  }

  static String _pathOf(String id) => '$_path/${Uri.encodeComponent(id)}';

  static TransactionTag _parse(Object? body) {
    if (body is! Map) throw const ForkApiException(200);
    return TransactionTag.fromJson(body.cast<String, dynamic>());
  }
}
