int billInteger(Object? number) => number is num ? number.toInt() : 0;

String? billOwnerName(Object? owner) => owner is Map ? owner['name']?.toString() : null;

/// What speaks for a transaction being the payment, by the server's names.
enum MatchReason {
  merchant,
  name,
  transfer,
  reference,
  amount,
  date;

  static List<MatchReason> parseAll(Object? names) => [
        for (final reason in values)
          if (names is List && names.contains(reason.name)) reason,
      ];
}

/// A transaction that pays a bill, or could.
class BillTransaction {
  final String id;
  final String name;
  final DateTime date;

  /// Without its sign, in minor units of its own [currency].
  final int cents;
  final String currency;
  final int centsPerUnit;
  final String? accountName;
  final List<MatchReason> matchReasons;

  /// What other bills leave of it, or null when none uses it.
  final int? remainingCents;

  const BillTransaction({
    required this.id,
    required this.name,
    required this.date,
    required this.cents,
    required this.currency,
    required this.centsPerUnit,
    required this.accountName,
    required this.matchReasons,
    required this.remainingCents,
  });

  static BillTransaction? tryParse(Object? json) {
    if (json is! Map) return null;

    final id = json['id']?.toString();
    final date = DateTime.tryParse(json['date']?.toString() ?? '');
    final centsPerUnit = billInteger(json['minor_unit_conversion']);
    if (id == null || date == null || centsPerUnit < 1) return null;

    final remaining = json['remaining_amount_cents'];
    return BillTransaction(
      id: id,
      name: json['name']?.toString() ?? '',
      date: date,
      cents: billInteger(json['amount_cents']).abs(),
      currency: json['currency']?.toString() ?? '',
      centsPerUnit: centsPerUnit,
      accountName: billOwnerName(json['account']),
      matchReasons: MatchReason.parseAll(json['match_reasons']),
      remainingCents: remaining is num ? remaining.toInt() : null,
    );
  }

  bool get isUsedUp => remainingCents == 0;
}

typedef BillCandidates = ({List<BillTransaction> ranked, List<BillTransaction> others});

/// A payment of one due date, or a match the server suggests as one.
class BillPayment {
  final String id;
  final DateTime paidOn;

  /// In minor units of the bill's currency.
  final int cents;
  final bool isSuggested;

  /// Whether it has a transaction, even one the user may not see.
  final bool isLinked;
  final BillTransaction? transaction;
  final double confidence;
  final List<MatchReason> matchReasons;

  const BillPayment({
    required this.id,
    required this.paidOn,
    required this.cents,
    required this.isSuggested,
    required this.isLinked,
    required this.transaction,
    required this.confidence,
    required this.matchReasons,
  });

  static BillPayment? tryParse(Object? json) {
    if (json is! Map) return null;

    final id = json['id']?.toString();
    final paidOn = DateTime.tryParse(json['paid_on']?.toString() ?? '');
    if (id == null || paidOn == null) return null;

    final confidence = json['match_confidence'];
    return BillPayment(
      id: id,
      paidOn: paidOn,
      cents: billInteger(json['amount_cents']),
      isSuggested: json['state'] == 'suggested',
      isLinked: json['linked'] == true,
      transaction: BillTransaction.tryParse(json['transaction']),
      confidence: confidence is num ? confidence.toDouble() : 0,
      matchReasons: MatchReason.parseAll(json['match_reasons']),
    );
  }
}
