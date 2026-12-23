import 'package:flutter/material.dart' show DateTimeRange;

enum ComparisonSpan { monthly, quarterly, yearly, last6Months, last12Months }

/// A period of the web's reports page, with the dates it uses for it
/// (ReportsController#default_start_date and #build_period_navigation).
class ComparisonPeriod {
  final ComparisonSpan span;
  final DateTime start;
  final DateTime end;

  const ComparisonPeriod._(this.span, this.start, this.end);

  factory ComparisonPeriod.current(ComparisonSpan span, DateTime today) => switch (span) {
        ComparisonSpan.monthly => ComparisonPeriod._month(today.year, today.month),
        ComparisonSpan.quarterly => ComparisonPeriod._quarter(today.year, _quarterStart(today)),
        ComparisonSpan.yearly => ComparisonPeriod._year(today.year, today),
        ComparisonSpan.last6Months => ComparisonPeriod._lastMonths(span, 6, today),
        ComparisonSpan.last12Months => ComparisonPeriod._lastMonths(span, 12, today),
      };

  ComparisonPeriod._month(int year, int month)
      : this._(ComparisonSpan.monthly, DateTime(year, month), DateTime(year, month + 1, 0));

  ComparisonPeriod._quarter(int year, int firstMonth)
      : this._(
          ComparisonSpan.quarterly,
          DateTime(year, firstMonth),
          DateTime(year, firstMonth + 3, 0),
        );

  // This year ends today, not in December
  ComparisonPeriod._year(int year, DateTime today)
      : this._(
          ComparisonSpan.yearly,
          DateTime(year),
          year == today.year
              ? DateTime(today.year, today.month, today.day)
              : DateTime(year, DateTime.december, 31),
        );

  ComparisonPeriod._lastMonths(ComparisonSpan span, int count, DateTime today)
      : this._(
          span,
          DateTime(today.year, today.month - count + 1),
          DateTime(today.year, today.month + 1, 0),
        );

  static int _quarterStart(DateTime date) => date.month - (date.month - 1) % 3;

  int get quarter => (start.month + 2) ~/ 3;

  DateTimeRange get range => DateTimeRange(start: start, end: end);

  /// Null for a span that always ends now.
  ComparisonPeriod? previous(DateTime today) => _moved(-1, today);

  /// Null for the latest period.
  ComparisonPeriod? next(DateTime today) {
    final following = _moved(1, today);
    return following == null || following.start.isAfter(today) ? null : following;
  }

  ComparisonPeriod? _moved(int steps, DateTime today) => switch (span) {
        ComparisonSpan.monthly => ComparisonPeriod._month(start.year, start.month + steps),
        ComparisonSpan.quarterly => ComparisonPeriod._quarter(start.year, start.month + 3 * steps),
        ComparisonSpan.yearly => ComparisonPeriod._year(start.year + steps, today),
        ComparisonSpan.last6Months || ComparisonSpan.last12Months => null,
      };

  @override
  bool operator ==(Object other) =>
      other is ComparisonPeriod && other.span == span && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(span, start, end);
}
