import 'package:flutter/foundation.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/database_helper.dart';

class FakeDatabase implements DatabaseHelper {
  Map<String, Map<String, dynamic>> rows;
  bool isBroken = false;

  FakeDatabase(List<Map<String, dynamic>> initial)
      : rows = {for (final row in initial) row['local_id'] as String: row};

  @override
  Future<List<Map<String, dynamic>>> getTransactions({String? accountId}) async {
    if (isBroken) throw StateError('broken');
    return rows.values.toList();
  }

  /// Changes [rows] between listing them and reading one again.
  void Function(String localId)? beforeReread;

  @override
  Future<Map<String, dynamic>?> getTransactionByLocalId(String localId) async {
    beforeReread?.call(localId);
    return rows[localId];
  }

  // Like SQLite, leaves the columns alone that are not given
  @override
  Future<int> updateTransaction(String localId, Map<String, dynamic> transaction) async {
    rows = {
      ...rows,
      localId: {...?rows[localId], ...transaction},
    };
    return 1;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeCategoriesProvider extends ChangeNotifier implements CategoriesProvider {
  final List<String> calls;

  @override
  List<models.Category> categories = [];
  @override
  bool isLoading = false;
  @override
  bool hasFetched = true;

  /// Holds back [fetchCategories] when set.
  Future<void>? fetching;

  FakeCategoriesProvider(this.calls);

  void finishLoading() {
    isLoading = false;
    notifyListeners();
  }

  @override
  void clear() => calls.add('clear categories');

  @override
  Future<void> fetchCategories({required String accessToken}) async {
    calls.add('fetch categories');
    await fetching;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeTransactionsProvider extends ChangeNotifier implements TransactionsProvider {
  final List<String> calls;

  FakeTransactionsProvider(this.calls);

  @override
  bool get isLoading => false;
  @override
  String? get error => null;

  @override
  Future<bool> uploadPending({required String accessToken}) async => true;

  @override
  Future<void> fetchTransactions({
    required String accessToken,
    String? accountId,
    bool forceSync = false,
  }) async {
    calls.add(forceSync ? 'sync transactions' : 'reload transactions');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
