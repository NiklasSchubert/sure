// sqflite only takes a factory of this type, which it does not export
// ignore_for_file: implementation_imports, depend_on_referenced_packages
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common/src/factory.dart';

/// The app's local database without the plugin. It answers only the
/// `column = ?` queries of DatabaseHelper. The app keeps the first database it
/// opens, so all tests of a file share [instance].
class FakeSqflite implements SqfliteDatabaseFactory, Database {
  static final instance = FakeSqflite._();

  FakeSqflite._();

  static void install() {
    if (databaseFactoryOrNull == null) databaseFactory = instance;
    instance.transactions = [];
    instance.accounts = [];
  }

  List<Map<String, Object?>> transactions = [];
  List<Map<String, Object?>> accounts = [];

  @override
  Future<String> getDatabasesPath() async => '/databases';

  @override
  Future<Database> openDatabase(String path, {OpenDatabaseOptions? options}) async => this;

  static bool _matches(Map<String, Object?> row, String? where, List<Object?>? whereArgs) {
    if (where == null) return true;
    return row[where.split(' ').first] == whereArgs?.single;
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    if (table != 'transactions') return accounts;
    return [
      for (final row in transactions)
        if (_matches(row, where, whereArgs)) {...row},
    ];
  }

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    if (table != 'transactions') {
      accounts = [...accounts.where((row) => row['id'] != values['id']), values];
      return 1;
    }
    transactions = [
      ...transactions.where((row) => row['local_id'] != values['local_id']),
      values,
    ];
    return 1;
  }

  @override
  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    transactions = [
      for (final row in transactions)
        if (_matches(row, where, whereArgs)) {...row, ...values} else row,
    ];
    return 1;
  }

  @override
  Future<int> delete(String table, {String? where, List<Object?>? whereArgs}) async {
    if (table != 'transactions') {
      accounts = [];
      return 1;
    }
    transactions = [
      for (final row in transactions)
        if (!_matches(row, where, whereArgs)) row,
    ];
    return 1;
  }

  @override
  Batch batch() => _FakeBatch(this);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Inserts at once instead of on commit.
class _FakeBatch implements Batch {
  final FakeSqflite _database;

  _FakeBatch(this._database);

  @override
  void insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) =>
      _database.insert(table, values);

  @override
  Future<List<Object?>> commit({bool? exclusive, bool? noResult, bool? continueOnError}) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
