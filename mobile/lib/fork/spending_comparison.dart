import 'package:flutter/material.dart' show DateTimeRange;
import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';
import 'transaction_filter.dart';

/// How far spending is from normal, by the steps of the web's treemap.
enum SpendingLevel { less, normal, more }

class SpendingCategory {
  // Category::UNCATEGORIZED_FILTER_VALUE on the server
  static const _uncategorized = '__uncategorized__';
  static const _aboutNormal = 0.15;

  // IncomeStatement::SpendingComparison::MIN_CHANGE
  static const _minChange = 1;

  /// For [TransactionFilter.categoryIds]. Null when no transaction can have
  /// the category, as with the server's own "Other Investments".
  final String? filterId;
  final String name;
  final String? color;

  /// In major units, like [normal] and [change], which are null without enough
  /// history. For display only.
  final double total;
  final double? normal;
  final double? change;

  /// 0.5 is 50% more than normal. Null when nothing is normal here.
  final double? ratio;

  /// A parent's own spending, listed among its subcategories.
  final bool isDirect;
  final List<SpendingCategory> subcategories;

  const SpendingCategory._({
    required this.filterId,
    required this.name,
    required this.color,
    required this.total,
    required this.normal,
    required this.change,
    required this.ratio,
    required this.isDirect,
    required this.subcategories,
  });

  factory SpendingCategory._fromJson(Map<dynamic, dynamic> json) {
    final isUncategorized = json['filter_value'] == _uncategorized;
    return SpendingCategory._(
      filterId: isUncategorized ? TransactionFilter.uncategorizedId : json['id'] as String?,
      name: json['name'] as String,
      color: json['color'] as String?,
      total: double.parse(json['total'] as String),
      normal: _number(json['normal']),
      change: _number(json['change']),
      ratio: _number(json['ratio']),
      isDirect: json['direct'] == true,
      subcategories: _list(json['subcategories']),
    );
  }

  static double? _number(Object? decimal) => decimal is String ? double.parse(decimal) : null;

  static List<SpendingCategory> _list(Object? json) => [
        if (json is List)
          for (final category in json) SpendingCategory._fromJson(category as Map),
      ];

  /// The change against normal, or null when it is too small to mention.
  double? get notableChange {
    final difference = change;
    return difference == null || difference.abs() < _minChange ? null : difference;
  }

  SpendingLevel get level {
    final difference = change;
    final share = ratio;
    if (difference == null) return SpendingLevel.normal;
    // Spending where none is normal
    if (share == null) return difference > 0 ? SpendingLevel.more : SpendingLevel.normal;
    if (share < -_aboutNormal) return SpendingLevel.less;
    return share < _aboutNormal ? SpendingLevel.normal : SpendingLevel.more;
  }

  List<SpendingCategory> get spentSubcategories =>
      subcategories.where((subcategory) => subcategory.total > 0).toList();
}

class SpendingComparison {
  final String currency;
  final bool isInProgress;
  final double total;

  /// Null, like [baseline], without enough history to say what is normal.
  final double? normalTotal;
  final DateTimeRange? baseline;
  final List<SpendingCategory> categories;

  const SpendingComparison._({
    required this.currency,
    required this.isInProgress,
    required this.total,
    required this.normalTotal,
    required this.baseline,
    required this.categories,
  });

  factory SpendingComparison._fromJson(Map<dynamic, dynamic> json) {
    final isComparable = json['comparable'] == true;
    final baseline = json['baseline_period'];
    return SpendingComparison._(
      currency: json['currency'] as String,
      isInProgress: json['in_progress'] == true,
      total: double.parse(json['total'] as String),
      normalTotal: isComparable ? SpendingCategory._number(json['normal_total']) : null,
      baseline: isComparable && baseline is Map
          ? DateTimeRange(
              start: DateTime.parse(baseline['start_date'] as String),
              end: DateTime.parse(baseline['end_date'] as String),
            )
          : null,
      categories: SpendingCategory._list(json['categories']),
    );
  }

  bool get isComparable => normalTotal != null && baseline != null;

  /// What was spent on, largest first.
  List<SpendingCategory> get spent =>
      categories.where((category) => category.total > 0).toList();

  /// Categories away from their normal, most increased first.
  List<SpendingCategory> get changed {
    final notable = [
      for (final category in categories)
        if (category.notableChange case final change?) (category: category, change: change),
    ]..sort((a, b) => b.change.compareTo(a.change));
    return [for (final entry in notable) entry.category];
  }
}

class SpendingComparisonService {
  static const _path = '/api/v1/spending_vs_normal';

  final ForkApiClient _api;

  SpendingComparisonService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// Throws [ForkApiException].
  Future<SpendingComparison> fetch({
    required String accessToken,
    required DateTimeRange period,
  }) async {
    final body = await _api.get(
      _path,
      accessToken: accessToken,
      query: {'start_date': _day(period.start), 'end_date': _day(period.end)},
    );
    if (body is! Map) throw const ForkApiException(200);
    try {
      return SpendingComparison._fromJson(body);
    } on FormatException {
      throw const ForkApiException(200);
    } on TypeError {
      throw const ForkApiException(200);
    }
  }

  static String _day(DateTime date) => date.toIso8601String().split('T').first;
}
