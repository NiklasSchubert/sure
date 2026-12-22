Map<String, dynamic> billJson(
  String id, {
  String? series,
  String name = 'Electricity',
  String due = '2026-06-16',
  String? snoozedUntil,
  String state = 'due',
  String currency = 'EUR',
  int centsPerUnit = 100,
  int expected = 8000,
  int paid = 0,
  int? remaining,
  bool amountOverridden = false,
  bool autopay = false,
  String? paymentUrl,
  bool canChange = true,
  List<Map<String, dynamic>>? payments,
}) {
  const closedStates = {'paid', 'skipped', 'missed'};
  return {
    'id': id,
    'recurring_transaction_id': series ?? 'series-$id',
    'name': name,
    'bill_type': 'bill',
    'due_on': due,
    'effective_due_on': snoozedUntil ?? due,
    'snoozed_until': snoozedUntil,
    'status': closedStates.contains(state) ? state : 'scheduled',
    'state': state,
    'currency': currency,
    'minor_unit_conversion': centsPerUnit,
    'expected_amount_cents': expected,
    'paid_amount_cents': paid,
    'remaining_amount_cents': remaining ?? expected - paid,
    'amount_overridden': amountOverridden,
    'autopay': autopay,
    'payment_url': paymentUrl,
    'can_change': canChange,
    'account': {'id': 'a1', 'name': 'Checking', 'account_type': 'depository'},
    'merchant': null,
    if (payments != null) 'payments': payments,
  };
}

Map<String, dynamic> transactionJson(
  String id, {
  String name = 'Power Company',
  String date = '2026-06-14',
  int cents = 8000,
  String currency = 'EUR',
  int centsPerUnit = 100,
  List<String> reasons = const [],
  int? remaining,
}) {
  return {
    'id': id,
    'name': name,
    'date': date,
    'amount_cents': cents,
    'currency': currency,
    'minor_unit_conversion': centsPerUnit,
    'account': {'id': 'a1', 'name': 'Checking', 'account_type': 'depository'},
    'match_reasons': reasons,
    'remaining_amount_cents': remaining,
  };
}

Map<String, dynamic> paymentJson(
  String id, {
  bool suggested = false,
  bool linked = false,
  Map<String, dynamic>? transaction,
  String paidOn = '2026-06-14',
  int cents = 8000,
  double? confidence,
  List<String> reasons = const [],
}) {
  return {
    'id': id,
    'state': suggested ? 'suggested' : 'confirmed',
    'paid_on': paidOn,
    'amount_cents': cents,
    'linked': linked || transaction != null,
    'match_confidence': confidence,
    'match_reasons': reasons,
    'transaction': transaction,
  };
}

Map<String, dynamic> suggestionJson(
  String id, {
  String name = 'Gym',
  int cents = 3000,
  String currency = 'EUR',
  int centsPerUnit = 100,
  String billType = 'bill',
  bool canChange = true,
}) {
  return {
    'id': id,
    'display_name': name,
    'bill_type': billType,
    'amount_cents': cents,
    'currency': currency,
    'minor_unit_conversion': centsPerUnit,
    'occurrence_count': 3,
    'next_expected_date': '2026-07-01',
    'recurrence_rules': [
      {'frequency': 'monthly', 'interval': 1, 'day_of_month': 1},
    ],
    'can_change': canChange,
    'account': null,
  };
}
