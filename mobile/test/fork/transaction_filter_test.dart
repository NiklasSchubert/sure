import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/transaction_filter.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/models/category.dart';
import 'package:sure_mobile/models/transaction.dart';

void main() {
  final food = Category(id: 'food', name: 'Food');
  final groceries = Category(id: 'groceries', name: 'Groceries', parent: food);
  final rent = Category(id: 'rent', name: 'Rent');
  final categoriesById = {for (final c in [food, groceries, rent]) c.id: c};

  Transaction transaction({
    String date = '2026-11-15',
    String accountId = 'checking',
    String? categoryId = 'groceries',
    String amount = '€42.50',
    String nature = 'expense',
    List<String> tagIds = const [],
  }) {
    return Transaction(
      id: 't',
      accountId: accountId,
      name: 'Shop',
      date: date,
      amount: amount,
      currency: 'EUR',
      nature: nature,
      categoryId: categoryId,
      tagIds: tagIds,
    );
  }

  bool matches(
    TransactionFilter filter,
    Transaction t, {
    TransactionMeta meta = const TransactionMeta(kind: 'standard'),
  }) {
    return filter.matches(t, meta: meta, categoriesById: categoriesById);
  }

  test('an empty filter matches everything and counts nothing', () {
    expect(TransactionFilter.none.isEmpty, isTrue);
    expect(TransactionFilter.none.activeCount, 0);
    expect(matches(TransactionFilter.none, transaction()), isTrue);
  });

  test('drops categories that no longer exist and keeps everything else', () {
    const filter = TransactionFilter(
      categoryIds: {'food', 'deleted', TransactionFilter.uncategorizedId},
      includeSubcategories: false,
      accountIds: {'checking'},
      tagIds: {'tag'},
      minAmount: 1,
      maxAmount: 2,
      types: {TransactionType.income},
      pendingOnly: true,
    );

    final kept = filter.keepingCategories({'food', 'rent'});

    expect(kept.categoryIds, {'food', TransactionFilter.uncategorizedId});
    expect(kept.activeGroups, filter.activeGroups);
    expect(kept.includeSubcategories, isFalse);
  });

  test('drops tags that no transaction has any more and keeps everything else', () {
    const filter = TransactionFilter(
      categoryIds: {'food'},
      includeSubcategories: false,
      accountIds: {'checking'},
      tagIds: {'trip', 'deleted'},
      minAmount: 1,
      maxAmount: 2,
      types: {TransactionType.income},
      pendingOnly: true,
    );

    final kept = filter.keepingTagsOf([transaction(), transaction(tagIds: ['trip', 'work'])]);

    expect(kept.tagIds, {'trip'});
    expect(kept.activeGroups, filter.activeGroups);
    expect(kept.includeSubcategories, isFalse);
  });

  group('date', () {
    final november = TransactionFilter(
      date: DateFilter(
        preset: DatePreset.custom,
        range: DateTimeRange(start: DateTime(2026, 11, 1), end: DateTime(2026, 11, 30)),
      ),
    );

    test('includes both ends of the range', () {
      expect(matches(november, transaction(date: '2026-11-01')), isTrue);
      expect(matches(november, transaction(date: '2026-11-30')), isTrue);
    });

    test('excludes days outside the range', () {
      expect(matches(november, transaction(date: '2026-10-31')), isFalse);
      expect(matches(november, transaction(date: '2026-12-01')), isFalse);
    });

    test('presets resolve relative to today', () {
      final now = DateTime(2026, 1, 15, 18, 30);

      final lastMonth = rangeForPreset(DatePreset.lastMonth, now);
      expect(lastMonth.start, DateTime(2025, 12, 1));
      expect(lastMonth.end, DateTime(2025, 12, 31));

      final thisMonth = rangeForPreset(DatePreset.thisMonth, now);
      expect(thisMonth.end, DateTime(2026, 1, 31));

      final last30 = rangeForPreset(DatePreset.last30Days, now);
      expect(last30.start, DateTime(2025, 12, 17));
      expect(last30.end, DateTime(2026, 1, 15));

      final thisYear = rangeForPreset(DatePreset.thisYear, now);
      expect(thisYear.start, DateTime(2026, 1, 1));
      expect(thisYear.end, DateTime(2026, 12, 31));
    });
  });

  group('accounts', () {
    const filter = TransactionFilter(accountIds: {'checking', 'card'});

    test('matches any selected account', () {
      expect(matches(filter, transaction(accountId: 'card')), isTrue);
    });

    test('rejects other accounts', () {
      expect(matches(filter, transaction(accountId: 'savings')), isFalse);
    });
  });

  group('categories', () {
    test('matches the selected category', () {
      const filter = TransactionFilter(categoryIds: {'rent'});
      expect(matches(filter, transaction(categoryId: 'rent')), isTrue);
    });

    test('a parent also matches its subcategories', () {
      const filter = TransactionFilter(categoryIds: {'food'});
      expect(matches(filter, transaction(categoryId: 'groceries')), isTrue);
    });

    test('a parent without its subcategories matches only itself', () {
      const filter = TransactionFilter(categoryIds: {'food'}, includeSubcategories: false);
      expect(matches(filter, transaction(categoryId: 'food')), isTrue);
      expect(matches(filter, transaction(categoryId: 'groceries')), isFalse);
    });

    test('clearing the categories includes subcategories again', () {
      const filter = TransactionFilter(categoryIds: {'food'}, includeSubcategories: false);
      expect(filter.clear(FilterGroup.categories).includeSubcategories, isTrue);
    });

    test('a subcategory does not match its parent', () {
      const filter = TransactionFilter(categoryIds: {'groceries'});
      expect(matches(filter, transaction(categoryId: 'food')), isFalse);
    });

    test('rejects other categories', () {
      const filter = TransactionFilter(categoryIds: {'rent'});
      expect(matches(filter, transaction(categoryId: 'groceries')), isFalse);
    });

    test('Uncategorized matches only transactions without a category', () {
      const filter = TransactionFilter(categoryIds: {TransactionFilter.uncategorizedId});
      expect(matches(filter, transaction(categoryId: null)), isTrue);
      expect(matches(filter, transaction(categoryId: 'rent')), isFalse);
    });
  });

  group('type', () {
    const transferMeta = TransactionMeta(kind: 'funds_movement');

    test('income matches inflows that are not transfers', () {
      const filter = TransactionFilter(types: {TransactionType.income});
      expect(matches(filter, transaction(nature: 'income')), isTrue);
      expect(matches(filter, transaction(nature: 'income'), meta: transferMeta), isFalse);
      expect(matches(filter, transaction(nature: 'expense')), isFalse);
    });

    test('expense matches outflows that are not transfers', () {
      const filter = TransactionFilter(types: {TransactionType.expense});
      expect(matches(filter, transaction()), isTrue);
      expect(matches(filter, transaction(), meta: transferMeta), isFalse);
    });

    test('transfer matches transfers in either direction', () {
      const filter = TransactionFilter(types: {TransactionType.transfer});
      expect(matches(filter, transaction(), meta: transferMeta), isTrue);
      expect(matches(filter, transaction(nature: 'income'), meta: transferMeta), isTrue);
      expect(matches(filter, transaction()), isFalse);
    });
  });

  group('amount', () {
    const filter = TransactionFilter(minAmount: 10, maxAmount: 50);

    test('compares the absolute amount, inclusive', () {
      expect(matches(filter, transaction(amount: '€10.00')), isTrue);
      expect(matches(filter, transaction(amount: '€50.00')), isTrue);
      expect(matches(filter, transaction(amount: '-€42.50', nature: 'income')), isTrue);
    });

    test('rejects amounts outside the bounds', () {
      expect(matches(filter, transaction(amount: '€9.99')), isFalse);
      expect(matches(filter, transaction(amount: '€50.01')), isFalse);
    });

    test('works with only one bound', () {
      const atLeast = TransactionFilter(minAmount: 100);
      expect(matches(atLeast, transaction(amount: '€150.00')), isTrue);
      expect(matches(atLeast, transaction(amount: '€99.00')), isFalse);
    });
  });

  group('tags', () {
    const filter = TransactionFilter(tagIds: {'trip', 'work'});

    test('matches any selected tag', () {
      expect(matches(filter, transaction(tagIds: ['home', 'work'])), isTrue);
    });

    test('rejects transactions without a selected tag', () {
      expect(matches(filter, transaction(tagIds: ['home'])), isFalse);
      expect(matches(filter, transaction()), isFalse);
    });
  });

  group('pending only', () {
    const filter = TransactionFilter(pendingOnly: true);

    test('matches pending transactions', () {
      expect(matches(filter, transaction(), meta: const TransactionMeta(pending: true)), isTrue);
    });

    test('rejects booked transactions', () {
      expect(matches(filter, transaction()), isFalse);
    });
  });

  test('combined groups all have to match', () {
    const filter = TransactionFilter(
      accountIds: {'checking'},
      categoryIds: {'food'},
      minAmount: 40,
    );

    expect(matches(filter, transaction()), isTrue);
    expect(matches(filter, transaction(accountId: 'card')), isFalse);
    expect(matches(filter, transaction(categoryId: 'rent')), isFalse);
    expect(matches(filter, transaction(amount: '€5.00')), isFalse);
  });

  test('clearing one group keeps the others', () {
    const filter = TransactionFilter(
      accountIds: {'checking'},
      tagIds: {'trip'},
      pendingOnly: true,
    );

    final cleared = filter.clear(FilterGroup.tags);

    expect(filter.activeCount, 3);
    expect(cleared.activeGroups, [FilterGroup.accounts, FilterGroup.pending]);
    expect(cleared.accountIds, {'checking'});
    expect(cleared.tagIds, isEmpty);
  });

  test('min and max count as one amount group', () {
    const filter = TransactionFilter(minAmount: 1, maxAmount: 2);

    expect(filter.activeCount, 1);
    expect(filter.clear(FilterGroup.amount).isEmpty, isTrue);
  });
}
