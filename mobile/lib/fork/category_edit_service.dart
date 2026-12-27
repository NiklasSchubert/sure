import 'package:http/http.dart' as http;

import '../models/category.dart' as models;
import 'api/fork_api_client.dart';

/// What the category form saves.
class CategoryDraft {
  final String name;
  final String color;

  /// Null leaves the choice to the server.
  final String? icon;

  /// Null for a top-level category.
  final String? parentId;

  const CategoryDraft({
    required this.name,
    required this.color,
    required this.icon,
    required this.parentId,
  });

  // Saving a subcategory gives it its parent's color, so it sends none
  Map<String, dynamic> toJson() => {
        'name': name,
        if (parentId == null) 'color': color,
        if (icon != null) 'icon': icon,
        'parent_id': parentId,
      };
}

/// Whether new categories are refused, and whether the user may change that.
/// [canEdit] is about the categories themselves.
typedef CategoryLock = ({bool isLocked, bool canChange, bool canEdit});

/// Reads all categories and writes them; upstream's CategoriesService only
/// reads single pages.
class CategoryEditService {
  static const _path = '/api/v1/categories';

  final ForkApiClient _api;

  CategoryEditService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// @throws [ForkApiException]
  Future<List<models.Category>> fetchAll({required String accessToken}) async {
    final all = await _api.getAllPages(_path, accessToken: accessToken, key: 'categories');
    return all.map(models.Category.fromJson).toList();
  }

  /// @throws [ForkApiException]
  Future<models.Category> create({
    required String accessToken,
    required CategoryDraft draft,
  }) async {
    final created = await _api.post(
      _path,
      accessToken: accessToken,
      body: {'category': draft.toJson()},
    );
    return _parse(created);
  }

  /// @throws [ForkApiException]
  Future<models.Category> update({
    required String accessToken,
    required String id,
    required CategoryDraft draft,
  }) async {
    final updated = await _api.patch(
      _pathOf(id),
      accessToken: accessToken,
      body: {'category': draft.toJson()},
    );
    return _parse(updated);
  }

  /// Without a [replacementId] the transactions end up uncategorized.
  ///
  /// @throws [ForkApiException]
  Future<void> delete({
    required String accessToken,
    required String id,
    String? replacementId,
  }) async {
    await _api.delete(
      _pathOf(id),
      accessToken: accessToken,
      query: {if (replacementId != null) 'replacement_category_id': replacementId},
    );
  }

  /// Returns the target as it is after the merge.
  ///
  /// @throws [ForkApiException]
  Future<models.Category> merge({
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

  /// Null when the server does not say, as an older one.
  Future<CategoryLock?> fetchLock({required String accessToken}) async {
    try {
      return _parseLock(await _api.get('$_path/lock', accessToken: accessToken));
    } on ForkApiException {
      return null;
    }
  }

  /// @throws [ForkApiException]
  Future<CategoryLock?> setLocked(bool isLocked, {required String accessToken}) async {
    final changed = await _api.patch(
      '$_path/lock',
      accessToken: accessToken,
      body: {'locked': isLocked},
    );
    return _parseLock(changed);
  }

  /// Adds the default categories the family lacks.
  ///
  /// @throws [ForkApiException]
  Future<void> addDefaults({required String accessToken}) async {
    await _api.post('$_path/defaults', accessToken: accessToken);
  }

  /// Deletes nothing unless there are exactly [count] categories.
  ///
  /// @throws [ForkApiException]
  Future<void> deleteAll({required String accessToken, required int count}) async {
    await _api.delete('$_path/all', accessToken: accessToken, query: {'count': '$count'});
  }

  /// How many transactions the user can see in the category itself, without
  /// its subcategories. Null when the server does not say.
  Future<int?> countTransactions({required String accessToken, required String id}) async {
    try {
      final page = await _api.get(
        '/api/v1/transactions',
        accessToken: accessToken,
        query: {'category_id': id, 'per_page': '1'},
      );
      final pagination = page is Map ? page['pagination'] : null;
      final total = pagination is Map ? pagination['total_count'] : null;
      return total is int ? total : null;
    } on ForkApiException {
      return null;
    }
  }

  static String _pathOf(String id) => '$_path/${Uri.encodeComponent(id)}';

  static CategoryLock? _parseLock(Object? body) {
    final isLocked = body is Map ? body['locked'] : null;
    if (body is! Map || isLocked is! bool) return null;
    return (
      isLocked: isLocked,
      canChange: body['can_change'] == true,
      canEdit: body['can_edit'] != false,
    );
  }

  static models.Category _parse(Object? body) {
    if (body is! Map) throw const ForkApiException(200);
    return models.Category.fromJson(body.cast<String, dynamic>());
  }
}
