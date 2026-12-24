import '../models/category.dart' as models;
import '../models/offline_transaction.dart';
import 'transaction_filter.dart';
import 'transaction_meta_store.dart';
import 'transfer_pairs.dart';

/// The transactions a filter and a search leave, newest first.
class ListedTransactions {
  final List<OfflineTransaction> rows;

  /// Transfers listed as one row for both of their halves.
  final Set<String> pairedIds;

  late final Map<DateTime, List<OfflineTransaction>> _rowsByMonth = _groupByMonth(rows);

  ListedTransactions._({required this.rows, required this.pairedIds});

  factory ListedTransactions.from(
    List<OfflineTransaction> transactions, {
    required TransactionFilter filter,
    required String query,
    required Map<String, models.Category> categoriesById,
    required TransactionMeta Function(String? transactionId) metaOf,
  }) {
    final needle = query.trim().toLowerCase();

    bool matches(OfflineTransaction t) {
      final isDeleting = t.syncStatus == SyncStatus.pendingDelete;
      if (isDeleting) return false;

      final passesFilter = filter.matches(
        t,
        meta: metaOf(t.id),
        categoriesById: categoriesById,
      );
      if (!passesFilter) return false;
      if (needle.isEmpty) return true;

      final categoryName =
          categoriesById[t.categoryId]?.displayName ?? t.categoryName ?? '';
      final haystack = [t.name, t.merchantName, t.notes, categoryName]
          .whereType<String>()
          .join(' ')
          .toLowerCase();
      return haystack.contains(needle);
    }

    final visible = transactions.where(matches).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final (:rows, :pairedIds) = collapseTransferPairs(visible, metaOf);
    return ListedTransactions._(rows: rows, pairedIds: pairedIds);
  }

  /// [month] is its first day.
  List<OfflineTransaction> inMonth(DateTime month) => _rowsByMonth[month] ?? const [];

  static Map<DateTime, List<OfflineTransaction>> _groupByMonth(List<OfflineTransaction> rows) {
    final rowsByMonth = <DateTime, List<OfflineTransaction>>{};
    for (final row in rows) {
      final month = monthOf(row);
      if (month != null) rowsByMonth.putIfAbsent(month, () => []).add(row);
    }
    return rowsByMonth;
  }
}

/// The first day of the month, null without a readable date.
DateTime? monthOf(OfflineTransaction transaction) {
  final date = DateTime.tryParse(transaction.date);
  return date == null ? null : DateTime(date.year, date.month);
}

/// Every month from the first to the last transaction and [currentMonth].
List<DateTime> monthRangeOf(
  List<OfflineTransaction> transactions, {
  required DateTime currentMonth,
}) {
  var first = currentMonth;
  var last = currentMonth;
  for (final month in transactions.map(monthOf).nonNulls) {
    if (month.isBefore(first)) first = month;
    if (month.isAfter(last)) last = month;
  }

  return [
    for (var m = first; !m.isAfter(last); m = DateTime(m.year, m.month + 1)) m,
  ];
}
