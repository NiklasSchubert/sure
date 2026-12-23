import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/spending_comparison_period.dart';

void main() {
  final today = DateTime(2026, 2, 15);

  for (final (span, start, end) in [
    (ComparisonSpan.monthly, DateTime(2026, 2), DateTime(2026, 2, 28)),
    (ComparisonSpan.quarterly, DateTime(2026), DateTime(2026, 3, 31)),
    (ComparisonSpan.yearly, DateTime(2026), DateTime(2026, 2, 15)),
    (ComparisonSpan.last6Months, DateTime(2025, 9), DateTime(2026, 2, 28)),
    (ComparisonSpan.last12Months, DateTime(2025, 3), DateTime(2026, 2, 28)),
  ]) {
    test('$span has the dates of the web and nothing after it', () {
      final period = ComparisonPeriod.current(span, today);

      expect(period.start, start);
      expect(period.end, end);
      expect(period.next(today), isNull);
    });
  }

  for (final (span, start, end) in [
    (ComparisonSpan.monthly, DateTime(2026), DateTime(2026, 1, 31)),
    (ComparisonSpan.quarterly, DateTime(2025, 10), DateTime(2025, 12, 31)),
    (ComparisonSpan.yearly, DateTime(2025), DateTime(2025, 12, 31)),
  ]) {
    test('$span goes back and forth', () {
      final current = ComparisonPeriod.current(span, today);
      final previous = current.previous(today)!;

      expect(previous.start, start);
      expect(previous.end, end);
      expect(previous.next(today), current);
    });
  }

  test('a rolling span has no previous period', () {
    expect(ComparisonPeriod.current(ComparisonSpan.last6Months, today).previous(today), isNull);
  });

  test('knows its quarter', () {
    expect(ComparisonPeriod.current(ComparisonSpan.quarterly, today).quarter, 1);
    expect(ComparisonPeriod.current(ComparisonSpan.quarterly, DateTime(2026, 12, 31)).quarter, 4);
  });
}
