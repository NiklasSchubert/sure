/// The web frequency picker's choices, named as the server names them.
enum FrequencyPreset {
  once,
  monthly,
  weekly,
  biweekly,
  semimonthly,
  quarterly,
  semiannual,
  annual,
  interval,

  /// A schedule the picker cannot express. It can only be kept as it is.
  custom,
}

enum IntervalUnit { weekly, monthly, yearly }

class RecurringSchedule {
  /// [dayOfMonth] for the last day of the month.
  static const lastDay = -1;

  final FrequencyPreset preset;
  final int? dayOfMonth;
  final int? secondDayOfMonth;

  /// 0 is Sunday.
  final int? weekday;
  final int? monthOfYear;
  final int? interval;
  final IntervalUnit? intervalUnit;
  final DateTime? onceOn;

  const RecurringSchedule(
    this.preset, {
    this.dayOfMonth,
    this.secondDayOfMonth,
    this.weekday,
    this.monthOfYear,
    this.interval,
    this.intervalUnit,
    this.onceOn,
  });

  /// Reads the `frequency_` fields of a declared bill.
  factory RecurringSchedule.fromBill(Map<String, dynamic> json) {
    return RecurringSchedule(
      FrequencyPreset.values.asNameMap()[json['frequency_preset']] ?? FrequencyPreset.custom,
      dayOfMonth: _int(json['frequency_day_of_month']),
      secondDayOfMonth: _int(json['frequency_second_day_of_month']),
      weekday: _int(json['frequency_weekday']),
      monthOfYear: _int(json['frequency_month_of_year']),
      interval: _int(json['frequency_interval']),
      intervalUnit: IntervalUnit.values.asNameMap()[json['frequency_interval_unit']],
      onceOn: _date(json['frequency_once_on']),
    );
  }

  /// Reads the rules of a listed series the way the server's
  /// `FrequencyPreset.detect` does. Null when the list carries no rules.
  static RecurringSchedule? fromSeries(Map<String, dynamic> json) {
    final rawRules = json['recurrence_rules'];
    if (rawRules is! List) return null;
    final rules = rawRules.whereType<Map>().toList();

    // Series from before there were rules repeat monthly
    if (rules.isEmpty) {
      return RecurringSchedule(
        FrequencyPreset.monthly,
        dayOfMonth: _int(json['expected_day_of_month']),
      );
    }
    if (rules.length == 1) {
      final rule = rules.first;
      return _isOnce(json, rule)
          ? RecurringSchedule(
              FrequencyPreset.once,
              onceOn: _date(json['anchor_date'] ?? json['next_expected_date']),
            )
          : _fromRule(rule);
    }
    if (rules.length == 2 && rules.every(_isMonthlyDay)) {
      return _fromTwoDays([for (final rule in rules) _int(rule['day_of_month']) ?? lastDay]);
    }
    return const RecurringSchedule(FrequencyPreset.custom);
  }

  static bool _isOnce(Map<String, dynamic> json, Map<dynamic, dynamic> rule) {
    final endsAfterOne = json['end_mode'] == 'after_count' && json['end_after_count'] == 1;
    final isYearlyDay = rule['frequency'] == 'yearly' &&
        rule['interval'] == 1 &&
        rule['day_of_month'] != null &&
        rule['weekday'] == null;
    return json['bill_type'] != 'installment' && endsAfterOne && isYearlyDay;
  }

  static bool _isMonthlyDay(Map<dynamic, dynamic> rule) =>
      rule['frequency'] == 'monthly' && rule['interval'] == 1 && rule['day_of_month'] != null;

  static RecurringSchedule _fromTwoDays(List<int> days) {
    int position(int day) => day == lastDay ? 32 : day;
    final [first, second] = [...days]..sort((a, b) => position(a).compareTo(position(b)));

    if (first == second) return RecurringSchedule(FrequencyPreset.monthly, dayOfMonth: first);
    return RecurringSchedule(
      FrequencyPreset.semimonthly,
      dayOfMonth: first,
      secondDayOfMonth: second,
    );
  }

  static RecurringSchedule _fromRule(Map<dynamic, dynamic> rule) {
    final unit = IntervalUnit.values.asNameMap()[rule['frequency']];
    final interval = _int(rule['interval']);
    final dayOfMonth = _int(rule['day_of_month']);
    // "The 3rd Friday" has no preset
    final hasNoPreset = unit != IntervalUnit.weekly && dayOfMonth == null;
    if (unit == null || interval == null || hasNoPreset) {
      return const RecurringSchedule(FrequencyPreset.custom);
    }

    final preset = switch ((unit, interval)) {
      (IntervalUnit.weekly, 1) => FrequencyPreset.weekly,
      (IntervalUnit.weekly, 2) => FrequencyPreset.biweekly,
      (IntervalUnit.monthly, 1) => FrequencyPreset.monthly,
      (IntervalUnit.monthly, 3) => FrequencyPreset.quarterly,
      (IntervalUnit.monthly, 6) => FrequencyPreset.semiannual,
      (IntervalUnit.yearly, 1) => FrequencyPreset.annual,
      _ => FrequencyPreset.interval,
    };
    return RecurringSchedule(
      preset,
      dayOfMonth: dayOfMonth,
      weekday: _int(rule['weekday']),
      monthOfYear: _int(rule['month_of_year']),
      interval: interval,
      intervalUnit: unit,
    );
  }

  bool get needsDayOfMonth => switch (preset) {
        FrequencyPreset.monthly ||
        FrequencyPreset.semimonthly ||
        FrequencyPreset.quarterly ||
        FrequencyPreset.semiannual ||
        FrequencyPreset.annual =>
          true,
        FrequencyPreset.interval => intervalUnit != IntervalUnit.weekly,
        _ => false,
      };

  bool get needsSecondDayOfMonth => preset == FrequencyPreset.semimonthly;

  bool get needsWeekday => switch (preset) {
        FrequencyPreset.weekly || FrequencyPreset.biweekly => true,
        FrequencyPreset.interval => intervalUnit == IntervalUnit.weekly,
        _ => false,
      };

  bool get needsMonthOfYear => switch (preset) {
        FrequencyPreset.annual => true,
        FrequencyPreset.interval => intervalUnit == IntervalUnit.yearly,
        _ => false,
      };

  /// Fills every detail another preset may need, so that switching to it
  /// starts from the day the series is due anyway.
  RecurringSchedule withDefaultsFrom(DateTime dueOn) {
    final day = dayOfMonth ?? dueOn.day;
    return RecurringSchedule(
      preset,
      dayOfMonth: day,
      secondDayOfMonth: secondDayOfMonth ?? (day == 15 ? lastDay : 15),
      weekday: weekday ?? dueOn.weekday % DateTime.daysPerWeek,
      monthOfYear: monthOfYear ?? dueOn.month,
      interval: interval ?? 2,
      intervalUnit: intervalUnit ?? IntervalUnit.monthly,
      onceOn: onceOn ?? dueOn,
    );
  }

  RecurringSchedule copyWith({
    FrequencyPreset? preset,
    int? dayOfMonth,
    int? secondDayOfMonth,
    int? weekday,
    int? monthOfYear,
    IntervalUnit? intervalUnit,
    DateTime? onceOn,
  }) {
    return RecurringSchedule(
      preset ?? this.preset,
      dayOfMonth: dayOfMonth ?? this.dayOfMonth,
      secondDayOfMonth: secondDayOfMonth ?? this.secondDayOfMonth,
      weekday: weekday ?? this.weekday,
      monthOfYear: monthOfYear ?? this.monthOfYear,
      interval: interval,
      intervalUnit: intervalUnit ?? this.intervalUnit,
      onceOn: onceOn ?? this.onceOn,
    );
  }

  static int? _int(Object? raw) => raw is num ? raw.toInt() : null;

  static DateTime? _date(Object? raw) => raw is String ? DateTime.tryParse(raw) : null;
}
