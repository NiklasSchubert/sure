import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models/category.dart' as models;
import '../providers/categories_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/database_helper.dart';
import '../services/log_service.dart';
import 'category_cache.dart';
import 'session.dart';

/// Per id of a changed category, what it is now: its new version, the category
/// that took its place, or null when its transactions are uncategorized.
typedef CategoryReplacements = Map<String, models.Category?>;

/// Counts the changes made on this device that shift what budgets add up:
/// changed categories, transactions given another one, and merged pending ones.
final categoryRevision = ValueNotifier<int>(0);

List<models.Category> withReplacements(
  List<models.Category> categories,
  CategoryReplacements replacements,
) {
  return [
    ...categories.where((category) => !replacements.containsKey(category.id)),
    for (final MapEntry(key: id, value: replacement) in replacements.entries)
      if (replacement != null && replacement.id == id) replacement,
  ];
}

/// Brings everything outside the Categories screen up to date after a change.
class CategoryChangePublisher {
  final CategoriesProvider _categoriesProvider;
  final TransactionsProvider _transactionsProvider;
  final CategoryCache _cache;
  final DatabaseHelper _database;
  final Session _session = Session.current;

  CategoryChangePublisher({
    required CategoriesProvider categoriesProvider,
    required TransactionsProvider transactionsProvider,
    CategoryCache? cache,
    DatabaseHelper? database,
  })  : _categoriesProvider = categoriesProvider,
        _transactionsProvider = transactionsProvider,
        _cache = cache ?? CategoryCache.instance,
        _database = database ?? DatabaseHelper.instance;

  factory CategoryChangePublisher.of(BuildContext context) => CategoryChangePublisher(
        categoriesProvider: context.read<CategoriesProvider>(),
        transactionsProvider: context.read<TransactionsProvider>(),
      );

  /// Remembers a deletion or merge that may have happened, until a later
  /// [catchUp] finds the categories gone.
  void expect(CategoryReplacements replacements) {
    _cache.unconfirmedReplacements = {..._cache.unconfirmedReplacements, ...replacements};
  }

  /// Publishes what a freshly loaded list shows to have changed unnoticed.
  Future<void> catchUp({
    required String accessToken,
    required List<models.Category> categories,
  }) async {
    if (_session.isOver) return;
    final byId = {for (final category in categories) category.id: category};
    final confirmed = {
      for (final MapEntry(key: id, value: replacement) in _cache.unconfirmedReplacements.entries)
        if (!byId.containsKey(id)) id: byId[replacement?.id],
    };
    if (confirmed.isEmpty && !_isProviderOutdated(categories)) {
      return _cache.replace(categories);
    }

    await publish(accessToken: accessToken, categories: categories, replacements: confirmed);
  }

  bool _isProviderOutdated(List<models.Category> categories) {
    if (!_categoriesProvider.hasFetched) return false;

    String encode(Iterable<models.Category> list) =>
        jsonEncode(list.map(CategoryCache.toJson).toList());
    final firstPage = categories.take(CategoryCache.providerPageSize);
    return encode(_categoriesProvider.categories) != encode(firstPage);
  }

  Future<void> _providerIdle() async {
    while (_categoriesProvider.isLoading) {
      final changed = Completer<void>();
      void onChange() {
        if (!changed.isCompleted) changed.complete();
      }

      _categoriesProvider.addListener(onChange);
      await changed.future;
      _categoriesProvider.removeListener(onChange);
    }
  }

  /// [categories] is the whole list after the change.
  Future<void> publish({
    required String accessToken,
    required List<models.Category> categories,
    required CategoryReplacements replacements,
  }) async {
    if (_session.isOver) return;
    _cache.unconfirmedReplacements = {
      for (final MapEntry(:key, :value) in _cache.unconfirmedReplacements.entries)
        if (!replacements.containsKey(key)) key: value,
    };
    await _replaceInCachedTransactions(replacements);
    await _cache.replace(categories);
    if (_session.isOver) return;
    categoryRevision.value++;

    // Side by side, so that a slow server does not keep old data on screen
    await Future.wait([
      _reloadProvider(accessToken, categories),
      _reloadTransactions(accessToken, replacements),
    ]);
  }

  Future<void> _reloadProvider(String accessToken, List<models.Category> categories) async {
    final hasOutdatedLoad = _categoriesProvider.isLoading;
    _categoriesProvider.clear();
    if (hasOutdatedLoad) {
      // It brings back the old list, also to the cache
      await _providerIdle();
      await _cache.replace(categories);
      if (_session.isOver) return;
      _categoriesProvider.clear();
    }
    await _categoriesProvider.fetchCategories(accessToken: accessToken);
  }

  Future<void> _reloadTransactions(String accessToken, CategoryReplacements replacements) async {
    await _transactionsProvider.fetchTransactions(accessToken: accessToken);
    if (_session.isOver) return;

    // A sync that was already running can write the old category back
    final movedTransactions = replacements.entries.any((entry) => entry.value?.id != entry.key);
    if (movedTransactions) {
      unawaited(
        _transactionsProvider.fetchTransactions(accessToken: accessToken, forceSync: true),
      );
    }
  }

  // Includes transactions not uploaded yet: the server would refuse them with
  // a category that no longer exists
  Future<void> _replaceInCachedTransactions(CategoryReplacements replacements) async {
    try {
      for (final listed in await _database.getTransactions()) {
        if (_session.isOver) return;
        final categoryId = listed['category_id'];
        if (!replacements.containsKey(categoryId)) continue;

        // An upload or edit may have changed the row since it was listed
        final localId = listed['local_id'] as String;
        final row = await _database.getTransactionByLocalId(localId);
        if (row == null || row['category_id'] != categoryId) continue;

        final replacement = replacements[categoryId];
        final newCategory = {
          'category_id': replacement?.id,
          'category_name': replacement?.name,
        };
        // SQLite leaves the other columns alone, the store on the web does not
        await _database.updateTransaction(localId, kIsWeb ? {...row, ...newCategory} : newCategory);
      }
    } catch (e) {
      LogService.instance.warning(
        'CategoryChangePublisher',
        'Could not update cached transactions: ${e.runtimeType}',
      );
    }
  }
}
