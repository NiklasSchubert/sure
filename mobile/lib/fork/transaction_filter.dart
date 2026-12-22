import 'package:flutter/material.dart' show DateTimeRange;

import '../models/category.dart' as models;
import '../models/transaction.dart';
import '../utils/amount_parser.dart';
import 'transaction_meta_store.dart';

enum FilterGroup { date, accounts, categories, type, amount, tags, pending }

enum TransactionType { income, expense, transfer }

enum DatePreset { thisMonth, lastMonth, last30Days, thisYear, custom }

DateTimeRange rangeForPreset(DatePreset preset, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  return switch (preset) {
    DatePreset.thisMonth => DateTimeRange(
        start: DateTime(now.year, now.month),
        end: DateTime(now.year, now.month + 1, 0),
      ),
    DatePreset.lastMonth => DateTimeRange(
        start: DateTime(now.year, now.month - 1),
        end: DateTime(now.year, now.month, 0),
      ),
    DatePreset.last30Days => DateTimeRange(
        start: today.subtract(const Duration(days: 29)),
        end: today,
      ),
    DatePreset.thisYear => DateTimeRange(
        start: DateTime(now.year),
        end: DateTime(now.year, 12, 31),
      ),
    DatePreset.custom => DateTimeRange(start: today, end: today),
  };
}

double? transactionMagnitude(Transaction transaction) {
  try {
    return AmountParser.parse(transaction.amount).value.abs();
  } on FormatException {
    return null;
  }
}

class DateFilter {
  final DatePreset preset;
  final DateTimeRange range;

  const DateFilter({required this.preset, required this.range});

  bool contains(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final start = DateTime(range.start.year, range.start.month, range.start.day);
    final end = DateTime(range.end.year, range.end.month, range.end.day);
    return !day.isBefore(start) && !day.isAfter(end);
  }
}

class TransactionFilter {
  static const uncategorizedId = '';

  final DateFilter? date;
  final Set<String> accountIds;
  // Holds [uncategorizedId] when "Uncategorized" is selected
  final Set<String> categoryIds;
  // Whether a selected parent category also matches its subcategories
  final bool includeSubcategories;
  final Set<TransactionType> types;
  final double? minAmount;
  final double? maxAmount;
  final Set<String> tagIds;
  final bool pendingOnly;

  const TransactionFilter({
    this.date,
    this.accountIds = const {},
    this.categoryIds = const {},
    this.includeSubcategories = true,
    this.types = const {},
    this.minAmount,
    this.maxAmount,
    this.tagIds = const {},
    this.pendingOnly = false,
  });

  static const none = TransactionFilter();

  List<FilterGroup> get activeGroups => [
        if (date != null) FilterGroup.date,
        if (accountIds.isNotEmpty) FilterGroup.accounts,
        if (categoryIds.isNotEmpty) FilterGroup.categories,
        if (types.isNotEmpty) FilterGroup.type,
        if (minAmount != null || maxAmount != null) FilterGroup.amount,
        if (tagIds.isNotEmpty) FilterGroup.tags,
        if (pendingOnly) FilterGroup.pending,
      ];

  int get activeCount => activeGroups.length;

  bool get isEmpty => activeGroups.isEmpty;

  TransactionFilter clear(FilterGroup group) {
    return TransactionFilter(
      date: group == FilterGroup.date ? null : date,
      accountIds: group == FilterGroup.accounts ? const {} : accountIds,
      categoryIds: group == FilterGroup.categories ? const {} : categoryIds,
      includeSubcategories: group == FilterGroup.categories || includeSubcategories,
      types: group == FilterGroup.type ? const {} : types,
      minAmount: group == FilterGroup.amount ? null : minAmount,
      maxAmount: group == FilterGroup.amount ? null : maxAmount,
      tagIds: group == FilterGroup.tags ? const {} : tagIds,
      pendingOnly: group == FilterGroup.pending ? false : pendingOnly,
    );
  }

  /// Without the categories that no longer exist, which nothing could match.
  TransactionFilter keepingCategories(Set<String> existingIds) {
    return TransactionFilter(
      date: date,
      accountIds: accountIds,
      categoryIds: categoryIds.intersection({...existingIds, uncategorizedId}),
      includeSubcategories: includeSubcategories,
      types: types,
      minAmount: minAmount,
      maxAmount: maxAmount,
      tagIds: tagIds,
      pendingOnly: pendingOnly,
    );
  }

  /// Without the tags that none of [transactions] has, which nothing could match.
  TransactionFilter keepingTagsOf(Iterable<Transaction> transactions) {
    final usedIds = {for (final transaction in transactions) ...transaction.tagIds};
    return TransactionFilter(
      date: date,
      accountIds: accountIds,
      categoryIds: categoryIds,
      includeSubcategories: includeSubcategories,
      types: types,
      minAmount: minAmount,
      maxAmount: maxAmount,
      tagIds: tagIds.intersection(usedIds),
      pendingOnly: pendingOnly,
    );
  }

  bool matches(
    Transaction transaction, {
    required TransactionMeta meta,
    required Map<String, models.Category> categoriesById,
  }) {
    return _matchesDate(transaction) &&
        _matchesAccount(transaction) &&
        _matchesCategory(transaction, categoriesById) &&
        _matchesType(transaction, meta) &&
        _matchesAmount(transaction) &&
        _matchesTags(transaction) &&
        (!pendingOnly || meta.pending);
  }

  bool _matchesDate(Transaction transaction) {
    final dateFilter = date;
    if (dateFilter == null) return true;

    final transactionDate = DateTime.tryParse(transaction.date);
    if (transactionDate == null) return false;
    return dateFilter.contains(transactionDate);
  }

  bool _matchesAccount(Transaction transaction) =>
      accountIds.isEmpty || accountIds.contains(transaction.accountId);

  bool _matchesCategory(
    Transaction transaction,
    Map<String, models.Category> categoriesById,
  ) {
    if (categoryIds.isEmpty) return true;

    final categoryId = transaction.categoryId ?? uncategorizedId;
    if (categoryIds.contains(categoryId)) return true;

    if (!includeSubcategories) return false;
    final parentId = categoriesById[categoryId]?.parent?.id;
    return parentId != null && categoryIds.contains(parentId);
  }

  bool _matchesType(Transaction transaction, TransactionMeta meta) {
    if (types.isEmpty) return true;

    final TransactionType type;
    if (meta.isTransfer) {
      type = TransactionType.transfer;
    } else if (transaction.isIncome) {
      type = TransactionType.income;
    } else {
      type = TransactionType.expense;
    }
    return types.contains(type);
  }

  bool _matchesAmount(Transaction transaction) {
    final min = minAmount;
    final max = maxAmount;
    if (min == null && max == null) return true;

    final magnitude = transactionMagnitude(transaction);
    if (magnitude == null) return false;

    final aboveMin = min == null || magnitude >= min;
    final belowMax = max == null || magnitude <= max;
    return aboveMin && belowMax;
  }

  bool _matchesTags(Transaction transaction) =>
      tagIds.isEmpty || transaction.tagIds.any(tagIds.contains);
}
