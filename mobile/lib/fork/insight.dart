import 'package:flutter/material.dart';

import '../utils/money_masker.dart';

typedef InsightCategory = ({String id, String name});

/// An observation the server wrote about the family's finances.
class Insight {
  final String id;
  final String type;
  final String title;
  final String body;
  final DateTime? generatedAt;

  final String? accountId;
  final List<InsightCategory> categories;
  final DateTimeRange? period;

  const Insight({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    this.generatedAt,
    this.accountId,
    this.categories = const [],
    this.period,
  });

  static Insight? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final title = json['title'];
    final body = json['body'];
    if (id is! String || title is! String || body is! String) return null;

    // Older servers do not send it
    final subject = json['subject'];
    final about = subject is Map ? subject : const <String, Object?>{};
    return Insight(
      id: id,
      type: '${json['type']}',
      title: title,
      body: body,
      generatedAt: DateTime.tryParse('${json['generated_at']}'),
      accountId: about['account_id']?.toString(),
      categories: _categories(about['categories']),
      period: _period(about['start_date'], about['end_date']),
    );
  }

  static List<InsightCategory> _categories(Object? json) => [
        if (json is List)
          for (final category in json)
            if (category case {'id': final String id, 'name': final String name}) (id: id, name: name),
      ];

  static DateTimeRange? _period(Object? start, Object? end) {
    final from = DateTime.tryParse('$start');
    final to = DateTime.tryParse('$end');
    if (from == null || to == null || to.isBefore(from)) return null;
    return DateTimeRange(start: from, end: to);
  }

  IconData get icon => switch (type) {
        'spending_anomaly' => Icons.show_chart,
        'cash_flow_warning' || 'budget_at_risk' => Icons.warning_amber,
        'net_worth_milestone' => Icons.emoji_events_outlined,
        'subscription_audit' => Icons.repeat,
        'savings_rate_change' => Icons.savings_outlined,
        'idle_cash' => Icons.account_balance_wallet_outlined,
        'budget_on_track' => Icons.check_circle_outline,
        'maintained_goal_depleted' => Icons.gpp_maybe_outlined,
        'bill_not_covered' => Icons.event_busy_outlined,
        'loan_payment_change' => Icons.account_balance_outlined,
        'bank_fees' => Icons.receipt_outlined,
        'fixed_commitments_ratio' => Icons.balance_outlined,
        _ => Icons.lightbulb_outline,
      };
}

// The rule of the web's InsightsHelper::INSIGHT_NUMERIC_FRAGMENT, and
// apostrophes, which some locales group digits with
final _numericFragment = RegExp(
  r"(?:\p{Sc}\s?)?\d(?:[\d.,'’\s]*\d)?(?:\s?(?:%|\p{Sc}))?",
  unicode: true,
);

/// Insights are finished sentences, so privacy mode hides every number in them,
/// as on the web, and leaves the words readable.
String maskInsightText(String text, {required bool hidden}) =>
    hidden ? text.replaceAll(_numericFragment, MoneyMasker.maskedNumber) : text;
