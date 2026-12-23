import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/quick_categorize_service.dart';

void main() {
  late List<http.Request> requests;

  QuickCategorizeService serviceAnswering(Object body, [int status = 200]) {
    requests = [];
    return QuickCategorizeService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(jsonEncode(body), status);
      }),
    );
  }

  Map<String, dynamic> transaction(String id, int cents, {String currency = 'EUR'}) => {
        'id': id,
        'name': 'Netflix $id',
        'date': '2026-11-15',
        'amount_cents': cents,
        'currency': currency,
        'account': {'id': 'checking', 'name': 'Checking'},
      };

  final group = {
    'name': 'Netflix',
    'grouping_key': 'Netflix',
    'transaction_type': 'expense',
    'transactions_count': 5,
    'totals': [
      {'currency': 'EUR', 'amount_cents': 4000},
      {'currency': 'HUF', 'amount_cents': 1500},
    ],
    'transactions': [
      transaction('a', 1000),
      transaction('b', 1500, currency: 'HUF'),
    ],
  };

  test('reads a page of groups', () async {
    final service = serviceAnswering({
      'uncategorized_count': 7,
      'recent_category_ids': ['food', 'fun'],
      'can_create_rules': true,
      'has_more': true,
      'groups': [group],
    });

    final page = await service.fetchGroups(accessToken: 't', offset: 3);

    expect(requests.single.method, 'GET');
    expect(requests.single.url.path, '/api/v1/transactions/categorize');
    expect(requests.single.url.queryParameters, {'offset': '3'});
    expect(page.uncategorizedCount, 7);
    expect(page.recentCategoryIds, ['food', 'fun']);
    expect(page.canCreateRules, isTrue);
    expect(page.hasMore, isTrue);
    expect(page.groups.single.ids, {'a', 'b'});
    expect(page.groups.single.notShownCount, 3);
    expect(page.groups.single.totals, {'EUR': 4000, 'HUF': 1500});
    expect(page.groups.single.transactions.first.accountName, 'Checking');
  });

  test('previews what a rule text finds', () async {
    final service = serviceAnswering(group);

    final matches =
        await service.fetchMatches(accessToken: 't', ruleText: 'Net & Co', isIncome: true);

    expect(requests.single.url.path, '/api/v1/transactions/categorize/matches');
    expect(requests.single.url.queryParameters, {
      'grouping_key': 'Net & Co',
      'transaction_type': 'income',
    });
    expect(matches.name, 'Netflix');
  });

  const answer = {
    'categorized_transaction_ids': ['a'],
    'skipped_transaction_ids': ['b'],
    'uncategorized_count': 4,
    'rule': {'id': 'r', 'name': 'Netflix'},
    'rule_failed': false,
    'undo_token': 'undo',
  };

  test('categorizes and creates a rule', () async {
    final service = serviceAnswering(answer);

    final outcome = await service.categorize(
      accessToken: 't',
      categoryId: 'fun',
      transactionIds: {'a', 'b'},
      isIncome: false,
      ruleText: 'Netflix',
    );

    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/api/v1/transactions/categorize');
    expect(jsonDecode(requests.single.body), {
      'categorization': {
        'category_id': 'fun',
        'transaction_ids': ['a', 'b'],
        'create_rule': true,
        'grouping_key': 'Netflix',
        'transaction_type': 'expense',
      },
    });
    expect(outcome.categorizedIds, {'a'});
    expect(outcome.skippedIds, {'b'});
    expect(outcome.uncategorizedCount, 4);
    expect(outcome.ruleName, 'Netflix');
    expect(outcome.undoToken, 'undo');
  });

  test('asks for no rule without a text', () async {
    await serviceAnswering(answer).categorize(
      accessToken: 't',
      categoryId: 'fun',
      transactionIds: {'a'},
      isIncome: false,
    );

    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    expect(body['categorization'], {
      'category_id': 'fun',
      'transaction_ids': ['a'],
    });
  });

  test('undoes with the token', () async {
    final service = serviceAnswering({
      'restored_transaction_ids': ['a'],
      'skipped_transaction_ids': <String>[],
      'rule_kept': true,
      'rule_had_run': true,
      'uncategorized_count': 5,
    });

    final outcome = await service.undo(accessToken: 't', undoToken: 'undo');

    expect(requests.single.url.path, '/api/v1/transactions/categorize/undo');
    expect(jsonDecode(requests.single.body), {'undo_token': 'undo'});
    expect(outcome.restoredIds, {'a'});
    expect(outcome.isRuleKept, isTrue);
    expect(outcome.hadRuleRun, isTrue);
  });

  test('takes an answer of another shape for a failure', () async {
    expect(
      serviceAnswering({'id': 'x'}).fetchGroups(accessToken: 't'),
      throwsA(isA<ForkApiException>()),
    );
  });

  test('a group shrinks by what is taken out of it', () {
    final rest = CategorizeGroup.fromJson(group).without({'b'});

    expect(rest.ids, {'a'});
    expect(rest.totalCount, 4);
    expect(rest.notShownCount, 3);
    expect(rest.totals, {'EUR': 4000});
  });

  test('knows whether its rule would find it', () {
    final byName = CategorizeGroup.fromJson(group);
    final byMerchant = CategorizeGroup.fromJson({...group, 'grouping_key': 'Netflix Inc.'});
    final bySpacedText = CategorizeGroup.fromJson({...group, 'grouping_key': ' NETFLIX  a'});

    expect(byName.isFoundByRule, isTrue);
    expect(byMerchant.isFoundByRule, isFalse);
    expect(bySpacedText.isFoundByRule, isTrue);
  });
}
