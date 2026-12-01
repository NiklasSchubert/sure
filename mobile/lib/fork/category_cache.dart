import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/category.dart' as models;
import '../services/log_service.dart';

/// Upstream's CategoriesProvider keeps categories in memory only, so without
/// this copy every row loses its icon and colour when the app starts offline.
class CategoryCache {
  static const _prefsKey = 'fork.categories.v1';

  static final CategoryCache instance = CategoryCache();

  List<models.Category> _categories = const [];
  String? _lastWritten;

  List<models.Category> get categories => _categories;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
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

  Future<void> save(List<models.Category> categories) async {
    if (categories.isEmpty) return;

    _categories = List.unmodifiable(categories);
    final encoded = jsonEncode(categories.map(toJson).toList());
    if (encoded == _lastWritten) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, encoded);
      _lastWritten = encoded;
    } catch (e) {
      LogService.instance.warning(
        'CategoryCache',
        'Could not persist categories: ${e.runtimeType}',
      );
    }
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
