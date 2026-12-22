import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/recurring_changes.dart';

void main() {
  const initial = <String, Object?>{
    'name': 'Rent',
    'category_id': 'c1',
    'bill_type': 'bill',
    'frequency_preset': 'monthly',
    'frequency_day_of_month': 5,
  };

  Map<String, Object?> changes(Map<String, Object?> edited) =>
      recurringChanges(initial: initial, current: {...initial, ...edited});

  test('nothing edited is nothing to send', () {
    expect(changes({}), isEmpty);
  });

  test('sends only what was edited, also when it was emptied', () {
    expect(changes({'name': 'Flat'}), {'name': 'Flat'});
    expect(changes({'category_id': null}), {'category_id': null});
  });

  test('sends the whole schedule when one part of it changes', () {
    expect(changes({'frequency_day_of_month': 6}), {
      'frequency_preset': 'monthly',
      'frequency_day_of_month': 6,
    });
  });

  test('sends the schedule along with a new kind', () {
    expect(changes({'bill_type': 'installment', 'end_after_count': 4}), {
      'bill_type': 'installment',
      'end_after_count': 4,
      'frequency_preset': 'monthly',
      'frequency_day_of_month': 5,
    });
  });
}
