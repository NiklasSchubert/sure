// sqflite only takes a factory of this type, which it does not export
// ignore_for_file: implementation_imports, depend_on_referenced_packages
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common/src/factory.dart';

/// The app's local database without the plugin. It answers only the
/// `column = ?`, `column IN (?, …)` and `column = ? AND other != ?` queries of
/// DatabaseHelper. The app keeps the first database it
/// opens, so all tests of a file share [instance].
class FakeSqflite implements SqfliteDatabaseFactory, Database {
  static final instance = FakeSqflite._();

  FakeSqflite._();

  static void install() {
    if (databaseFactoryOrNull == null) databaseFactory = instance;
    instance.transactions = [];
    instance._changes++;
    instance.accounts = [];
    instance.trips = 0;
  }

  List<Map<String, Object?>> transactions = [];
  List<Map<String, Object?>> accounts = [];

  String databasesPath = '/databases';

  /// How often rows were read or written, a batch being one time.
  int trips = 0;

  int _changes = 0;

  /// Only DatabaseHelper's question for the number of changes.
  @override
  Future<List<Map<String, Object?>>> rawQuery(String sql, [List<Object?>? arguments]) async => [
        {'total_changes()': _changes},
      ];

  @override
  Future<String> getDatabasesPath() async => databasesPath;

  @override
  Future<Database> openDatabase(String path, {OpenDatabaseOptions? options}) async => this;

  static bool _matches(Map<String, Object?> row, String? where, List<Object?>? whereArgs) {
    if (where == null) return true;
    final value = row[where.split(' ').first];
    if (where.contains(' AND ')) {
      final other = row[where.split(' AND ').last.split(' ').first];
      return value == whereArgs!.first && other != whereArgs.last;
    }
    return where.contains(' IN ') ? whereArgs!.contains(value) : value == whereArgs?.single;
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
    trips++;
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
    trips++;
    _changes++;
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
    trips++;
    _changes++;
    transactions = [
      for (final row in transactions)
        if (_matches(row, where, whereArgs)) {...row, ...values} else row,
    ];
    return 1;
  }

  @override
  Future<int> delete(String table, {String? where, List<Object?>? whereArgs}) async {
    trips++;
    _changes++;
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
  Future<T> transaction<T>(Future<T> Function(Transaction txn) action, {bool? exclusive}) =>
      action(_FakeTransaction(this));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTransaction implements Transaction {
  final FakeSqflite _database;

  _FakeTransaction(this._database);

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
  }) =>
      _database.query(table, where: where, whereArgs: whereArgs);

  @override
  Batch batch() => _FakeBatch(_database);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBatch implements Batch {
  final FakeSqflite _database;
  final _operations = <Future<void> Function()>[];

  _FakeBatch(this._database);

  @override
  void insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) =>
      _operations.add(() => _database.insert(table, values));

  @override
  void update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) =>
      _operations.add(() => _database.update(table, values, where: where, whereArgs: whereArgs));

  @override
  void delete(String table, {String? where, List<Object?>? whereArgs}) =>
      _operations.add(() => _database.delete(table, where: where, whereArgs: whereArgs));

  @override
  Future<List<Object?>> commit({bool? exclusive, bool? noResult, bool? continueOnError}) async {
    final tripsBefore = _database.trips;
    for (final operation in _operations) {
      await operation();
    }
    _database.trips = tripsBefore + 1;
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
