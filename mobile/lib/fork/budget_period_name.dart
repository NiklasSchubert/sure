import 'dart:ui';

import 'package:intl/intl.dart';

/// The name of a budget's period, which reads bring in English only.
class BudgetPeriodName {
  final String _fromServer;
  final DateTime? _start;
  final DateTime? _end;

  const BudgetPeriodName(this._fromServer, {required DateTime? start, required DateTime? end})
      : _start = start,
        _end = end;

  factory BudgetPeriodName.fromJson(Object? budget) {
    if (budget is! Map) return const BudgetPeriodName('', start: null, end: null);
    return BudgetPeriodName(
      budget['name']?.toString() ?? '',
      start: DateTime.tryParse('${budget['start_date']}'),
      end: DateTime.tryParse('${budget['end_date']}'),
    );
  }

  String inLanguage(Locale locale) {
    final (start, end) = (_start, _end);
    if (locale.languageCode != 'de' || start == null || end == null) return _fromServer;

    final language = locale.toString();
    final lastOfMonth = DateTime(start.year, start.month + 1, 0);
    if (start.day == 1 && end == lastOfMonth) return DateFormat.yMMMM(language).format(start);

    final firstDay = DateFormat.MMMd(language).format(start);
    return '$firstDay – ${DateFormat.yMMMd(language).format(end)}';
  }
}
