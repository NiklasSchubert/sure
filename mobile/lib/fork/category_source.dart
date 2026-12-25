import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/category.dart' as models;
import '../providers/categories_provider.dart';
import 'category_cache.dart';

/// The categories of [provider], or the stored ones as long as it has none. Those
/// of [seen] stay in the list while the provider loads again without them, as
/// after a new one was created.
List<models.Category> knownCategories(
  CategoriesProvider provider, {
  List<models.Category> seen = const [],
}) {
  final fetched = provider.categories;
  final known = fetched.isNotEmpty ? fetched : CategoryCache.instance.categories;
  final knownIds = {for (final category in known) category.id};
  return [...known, ...seen.where((category) => !knownIds.contains(category.id))];
}

/// Loads the categories for a form and tells when there are more.
class CategorySource extends ChangeNotifier {
  final CategoriesProvider _provider;

  /// Shown while the provider starts over with an empty list.
  List<models.Category> _latest = const [];
  List<models.Category> _seen = const [];
  bool _isLoading = false;
  bool _isDisposed = false;

  CategorySource(CategoriesProvider provider) : _provider = provider {
    _provider.addListener(_onProviderChanged);
    _keepLatest();
  }

  List<models.Category> get categories {
    final known = knownCategories(_provider, seen: _seen);
    return known.isEmpty ? _latest : known;
  }

  void _onProviderChanged() {
    _keepLatest();
    notifyListeners();
  }

  void _keepLatest() => _latest = categories;

  /// Whether the first categories may still come.
  bool get isLoading => (_isLoading || _provider.isLoading) && categories.isEmpty;

  /// Keeps those of a picker, which can have created one.
  void remember(List<models.Category> seen) {
    _seen = seen;
    _keepLatest();
    notifyListeners();
  }

  Future<void> load({required Future<String?> Function() accessToken}) async {
    _isLoading = true;
    try {
      if (CategoryCache.instance.categories.isEmpty) {
        await CategoryCache.instance.load();
        _onProviderChanged();
      }
      final token = await accessToken();
      if (token != null) await _provider.fetchCategories(accessToken: token);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // A form can close before the server answers
  @override
  void notifyListeners() {
    if (!_isDisposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _provider.removeListener(_onProviderChanged);
    super.dispose();
  }
}
