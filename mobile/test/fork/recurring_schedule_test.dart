import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/recurring_schedule.dart';
import 'package:sure_mobile/fork/strings/recurring_strings.dart';

void main() {
  const english = RecurringStrings(Locale('en'));
  const german = RecurringStrings(Locale('de'));

  Map<String, dynamic> rule(
    String frequency, {
    int interval = 1,
    int? day,
    int? weekday,
    int? ordinal,
    int? month,
  }) {
    return {
      'frequency': frequency,
      'interval': interval,
      'day_of_month': day,
      'weekday': weekday,
      'weekday_ordinal': ordinal,
      'month_of_year': month,
    };
  }

  RecurringSchedule read(
    List<Map<String, dynamic>> rules, {
    Map<String, dynamic> series = const {},
  }) {
    final schedule = RecurringSchedule.fromSeries({
      'expected_day_of_month': 5,
      'recurrence_rules': rules,
      ...series,
    });
    return schedule!;
  }

  group('a listed series', () {
    final cases = [
      ([], 'Monthly on the 5th', 'Monatlich am 5.'),
      ([rule('monthly', day: 31)], 'Monthly on the 31st', 'Monatlich am 31.'),
      ([rule('monthly', day: -1)], 'Monthly on the last day', 'Monatlich am letzten Tag'),
      ([rule('weekly', weekday: 0)], 'Weekly on Sunday', 'Wöchentlich am Sonntag'),
      (
        [rule('weekly', weekday: 5, interval: 2)],
        'Every 2 weeks on Friday',
        'Alle 2 Wochen am Freitag',
      ),
      (
        [rule('weekly', weekday: 5, interval: 3)],
        'Every 3 weeks on Friday',
        'Alle 3 Wochen am Freitag',
      ),
      (
        [rule('monthly', day: 12, interval: 3)],
        'Quarterly on the 12th',
        'Vierteljährlich am 12.',
      ),
      (
        [rule('monthly', day: 2, interval: 6)],
        'Every 6 months on the 2nd',
        'Alle 6 Monate am 2.',
      ),
      (
        [rule('monthly', day: 3, interval: 2)],
        'Every 2 months on the 3rd',
        'Alle 2 Monate am 3.',
      ),
      (
        [rule('yearly', day: 1, month: 3)],
        'Yearly on March 1st',
        'Jährlich am 1. März',
      ),
      (
        [rule('yearly', day: -1, month: 2, interval: 2)],
        'Every 2 years on the last day of February',
        'Alle 2 Jahre am letzten Tag im Februar',
      ),
      (
        [rule('monthly', day: -1), rule('monthly', day: 15)],
        'Twice a month, the 15th and last day',
        'Zweimal im Monat, am 15. und letzten Tag',
      ),
      (
        [rule('monthly', day: 15), rule('monthly', day: 15)],
        'Monthly on the 15th',
        'Monatlich am 15.',
      ),
      (
        [rule('monthly', weekday: 5, ordinal: 3)],
        'Custom schedule',
        'Eigener Zeitplan',
      ),
      (
        [rule('weekly', weekday: 1), rule('weekly', weekday: 4)],
        'Custom schedule',
        'Eigener Zeitplan',
      ),
    ];

    for (final (rules, inEnglish, inGerman) in cases) {
      test('reads as "$inEnglish"', () {
        final schedule = read(rules.cast<Map<String, dynamic>>());
        expect(english.scheduleText(schedule), inEnglish);
        expect(german.scheduleText(schedule), inGerman);
      });
    }

    test('with a single yearly payment is a one-off, but a plan of one is not', () {
      const endsAfterOne = {'end_mode': 'after_count', 'end_after_count': 1, 'anchor_date': '2026-12-24'};
      final yearly = [rule('yearly', day: 24, month: 12)];

      final once = read(yearly, series: {...endsAfterOne, 'bill_type': 'bill'});
      final plan = read(yearly, series: {...endsAfterOne, 'bill_type': 'installment'});

      expect(once.preset, FrequencyPreset.once);
      expect(once.onceOn, DateTime(2026, 12, 24));
      expect(plan.preset, FrequencyPreset.annual);
    });

    test('without rules in the answer has no schedule', () {
      expect(RecurringSchedule.fromSeries({'expected_day_of_month': 5}), isNull);
    });
  });

  test('another preset starts from the day the series is due', () {
    final sunday15th = DateTime(2026, 11, 15);
    final schedule =
        const RecurringSchedule(FrequencyPreset.weekly).withDefaultsFrom(sunday15th);

    expect(schedule.weekday, 0);
    expect(schedule.dayOfMonth, 15);
    expect(schedule.secondDayOfMonth, RecurringSchedule.lastDay);
    expect(schedule.monthOfYear, 11);
    expect(schedule.onceOn, sunday15th);
  });

  test('defaults keep the details a series has', () {
    final schedule = const RecurringSchedule(
      FrequencyPreset.semimonthly,
      dayOfMonth: 1,
      secondDayOfMonth: 20,
    ).withDefaultsFrom(DateTime(2026, 11, 15));

    expect((schedule.dayOfMonth, schedule.secondDayOfMonth), (1, 20));
  });
}
