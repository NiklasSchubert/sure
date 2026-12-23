import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/budgets_tab.dart';
import 'package:sure_mobile/fork/insight.dart';
import 'package:sure_mobile/fork/insight_link.dart';
import 'package:sure_mobile/fork/recurring_screen.dart';
import 'package:sure_mobile/fork/strings/insight_strings.dart';
import 'package:sure_mobile/fork/transaction_filter.dart';
import 'package:sure_mobile/fork/transactions_tab_screen.dart';
import 'package:sure_mobile/models/account.dart';

import '../support/insight_fixtures.dart';

void main() {
  const strings = InsightStrings(Locale('en'));
  final checking = Account(
    id: 'checking',
    name: 'Checking',
    balance: '€1.00',
    currency: 'EUR',
    accountType: 'depository',
  );

  InsightLink? linkOf(String type, {Map<String, dynamic>? subject}) => insightLink(
        Insight.tryParse(insightJson('i1', type: type, subject: subject))!,
        accounts: [checking],
        strings: strings,
        today: DateTime(2026, 6, 30, 18),
      );

  group('masking', () {
    const cases = {
      'You spent €1,234.56 (142%) in 3 months.': 'You spent •••• (••••) in •••• months.',
      'Es fehlen 1.234,56\u00A0€, rund 12 % mehr.': 'Es fehlen ••••, rund •••• mehr.',
      "Balance CHF 1'234.50 now": 'Balance CHF •••• now',
      'Stand 1\u202F234,00 kr.': 'Stand •••• kr.',
      'Your budget is on track': 'Your budget is on track',
    };
    cases.forEach((text, masked) {
      test('hides every number of "$text"', () {
        expect(maskInsightText(text, hidden: true), masked);
        expect(maskInsightText(text, hidden: false), text);
      });
    });
  });

  test('parses an insight without a subject and rejects one without a text', () {
    final insight = Insight.tryParse(insightJson('i1'))!;
    expect(insight.categories, isEmpty);
    expect(insight.accountId, isNull);
    expect(insight.period, isNull);
    expect(insight.generatedAt, DateTime.utc(2026, 6, 14, 5, 45));

    expect(Insight.tryParse({'id': 'i1', 'title': 'No body'}), isNull);
  });

  group('links', () {
    test('a spending anomaly opens its category, without dates as on the web', () {
      final link = linkOf('spending_anomaly', subject: subjectJson(
        categories: {'c1': 'Dining'}, start: '2026-06-01', end: '2026-06-30',
      ))!;

      expect(link.label, 'View Dining transactions');
      final filter = (link.screen as TransactionsTabScreen).initialFilter;
      expect(filter.categoryIds, {'c1'});
      expect(filter.date, isNull);
    });

    test('bank fees open the fees of the account in that time', () {
      final link = linkOf('bank_fees', subject: subjectJson(
        accountId: 'checking', categories: {'f': 'Fees'}, start: '2026-06-01', end: '2026-06-30',
      ))!;

      final filter = (link.screen as TransactionsTabScreen).initialFilter;
      expect(filter.accountIds, {'checking'});
      expect(filter.categoryIds, {'f'});
      expect(filter.types, {TransactionType.expense, TransactionType.income});
      expect(filter.date!.contains(DateTime(2026, 6, 30)), isTrue);
      expect(filter.date!.contains(DateTime(2026, 7)), isFalse);
    });

    test('a savings rate opens its months', () {
      final link = linkOf('savings_rate_change',
          subject: subjectJson(start: '2026-03-01', end: '2026-05-31'))!;

      final filter = (link.screen as TransactionsTabScreen).initialFilter;
      expect(filter.activeGroups, [FilterGroup.date]);
    });

    for (final type in ['idle_cash', 'bill_not_covered', 'loan_payment_change']) {
      test('$type opens its account', () {
        final link = linkOf(type, subject: subjectJson(accountId: 'checking'))!;

        expect((link.screen as TransactionsTabScreen).account, checking);
        expect(linkOf(type, subject: subjectJson(accountId: 'unknown')), isNull);
      });
    }

    for (final type in ['subscription_audit', 'cash_flow_warning', 'fixed_commitments_ratio']) {
      test('$type opens the recurring transactions', () {
        expect(linkOf(type)!.screen, isA<RecurringScreen>());
      });
    }

    for (final type in ['budget_at_risk', 'budget_on_track']) {
      test('$type opens the budget while its period lasts', () {
        InsightLink? linkFor(String start, String end) =>
            linkOf(type, subject: subjectJson(start: start, end: end));

        expect(linkFor('2026-06-01', '2026-06-30')!.screen, isA<BudgetsTab>());
        expect(linkFor('2026-05-01', '2026-05-31'), isNull);
      });
    }

    for (final type in [
      'spending_anomaly', 'bank_fees', 'savings_rate_change', 'idle_cash', //
      'net_worth_milestone', 'budget_at_risk', 'maintained_goal_depleted', 'from_the_future',
    ]) {
      test('$type has no link without a subject', () => expect(linkOf(type), isNull));
    }
  });
}
