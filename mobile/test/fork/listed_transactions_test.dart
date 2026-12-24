import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/listed_transactions.dart';
import 'package:sure_mobile/fork/memo.dart';
import 'package:sure_mobile/fork/transaction_filter.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/models/offline_transaction.dart';

OfflineTransaction _on(String date, {String? name, SyncStatus status = SyncStatus.synced}) =>
    OfflineTransaction(
      id: name ?? date,
      localId: 'local-${name ?? date}',
      accountId: 'checking',
      name: name ?? date,
      date: date,
      amount: '€1.00',
      currency: 'EUR',
      nature: 'expense',
      syncStatus: status,
    );

ListedTransactions _list(List<OfflineTransaction> transactions, {String query = ''}) =>
    ListedTransactions.from(
      transactions,
      filter: TransactionFilter.none,
      query: query,
      categoriesById: const {},
      metaOf: (_) => TransactionMeta.unknown,
    );

void main() {
  group('ListedTransactions', () {
    test('puts each transaction into its month, newest first', () {
      final listed = _list([
        _on('2026-11-30'),
        _on('2026-12-01'),
        _on('2025-12-31'),
        _on('2026-12-31'),
        _on('unknown'),
      ]);

      List<String> datesIn(int year, int month) =>
          listed.inMonth(DateTime(year, month)).map((t) => t.date).toList();
      expect(datesIn(2026, 12), ['2026-12-31', '2026-12-01']);
      expect(datesIn(2026, 11), ['2026-11-30']);
      expect(datesIn(2025, 12), ['2025-12-31']);
      expect(datesIn(2026, 10), isEmpty);
      expect(listed.rows, hasLength(5));
    });

    test('leaves out what the search does not find or is being deleted', () {
      final listed = _list(
        [
          _on('2026-12-01', name: 'Bakery'),
          _on('2026-12-02', name: 'Hotel'),
          _on('2026-12-03', name: 'Old bakery', status: SyncStatus.pendingDelete),
        ],
        query: ' BAKERY ',
      );

      expect(listed.rows.map((t) => t.name), ['Bakery']);
      expect(listed.inMonth(DateTime(2026, 12)).map((t) => t.name), ['Bakery']);
    });
  });

  group('monthRangeOf', () {
    final december = DateTime(2026, 12);

    test('has every month between the first and the last transaction', () {
      final months = monthRangeOf([_on('2027-01-05'), _on('2026-10-31')], currentMonth: december);

      expect(months, [DateTime(2026, 10), DateTime(2026, 11), december, DateTime(2027)]);
    });

    test('is the current month without transactions', () {
      expect(monthRangeOf([], currentMonth: december), [december]);
    });
  });

  test('Memo computes again only for other inputs', () {
    final memo = Memo<int>();
    var runs = 0;
    int read(List<Object?> inputs) => memo.of(inputs, () => ++runs);

    expect(read([['a'], 1]), 1);
    expect(read([['a'], 1]), 1);
    expect(read([['b'], 1]), 2);
    expect(read([['b'], 2]), 3);
    expect(read([['a'], 1]), 4);
  });
}
