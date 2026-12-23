import 'dart:convert';


import '../models/category.dart' as models;
import '../services/log_service.dart';
import 'session.dart';

/// Upstream's CategoriesProvider keeps categories in memory only, so without
/// this copy every row loses its icon and colour when the app starts offline.
class CategoryCache implements LocalData {
  static const _prefsKey = 'fork.categories.v1';

  /// CategoriesProvider loads this many categories and no further page.
  static const providerPageSize = 100;

  static CategoryCache get instance => Session.current.keep(CategoryCache.new);

  final _session = Session.current;

  List<models.Category> _categories = const [];
  String? _lastWritten;

  List<models.Category> get categories => _categories;

  /// Deletions and merges whose answer got lost, so they may have happened:
  /// what takes the place of each category, null for nothing.
  Map<String, models.Category?> unconfirmedReplacements = const {};

  Future<void> load() async {
    try {
      final raw = await _session.read(_prefsKey);
      if (raw == null) return;

      final decoded = jsonDecode(raw) as List<dynamic>;
      _categories = [
        for (final json in decoded)
          models.Category.fromJson(Map<String, dynamic>.from(json as Map)),
      ];
      _lastWritten = raw;
    } catch (e) {
      LogService.instance.warning(
        'CategoryCache',
        'Could not load cached categories: ${e.runtimeType}',
      );
    }
  }

  /// Keeps what the provider holds, unless that is less than what is known:
  /// nothing before it loaded, or only the first page.
  Future<void> save(List<models.Category> categories) async {
    final isFirstPageOnly =
        categories.length == providerPageSize && _categories.length > providerPageSize;
    if (categories.isEmpty || isFirstPageOnly) return;
    await replace(categories);
  }

  Future<void> replace(List<models.Category> categories) async {
    _categories = List.unmodifiable(categories);
    final encoded = jsonEncode(categories.map(toJson).toList());
    if (encoded == _lastWritten) return;
    // Set first, so that of two writes at once the later one is not skipped
    _lastWritten = encoded;

    try {
      await _session.write(_prefsKey, encoded);
    } catch (e) {
      _lastWritten = null;
      LogService.instance.warning(
        'CategoryCache',
        'Could not persist categories: ${e.runtimeType}',
      );
    }
  }

  @override
  void clear() {
    _categories = const [];
    _lastWritten = null;
    unconfirmedReplacements = const {};
  }

  // The shape Category.fromJson reads; upstream has no toJson
  static Map<String, dynamic> toJson(models.Category category) {
    final parent = category.parent;
    return {
      'id': category.id,
      'name': category.name,
      'color': category.color,
      'icon': category.icon,
      'parent': parent == null ? null : toJson(parent),
      'subcategories_count': category.subcategoriesCount,
    };
  }
}
