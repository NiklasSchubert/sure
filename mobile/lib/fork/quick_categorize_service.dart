import 'package:http/http.dart' as http;

import '../services/response_list_parser.dart';
import 'api/fork_api_client.dart';

class GroupedTransaction {
  final String id;
  final String name;
  final String date;
  final String accountName;

  /// In the server's minor units and sign: positive is money going out.
  final int amountCents;
  final String currency;

  const GroupedTransaction({
    required this.id,
    required this.name,
    required this.date,
    required this.accountName,
    required this.amountCents,
    required this.currency,
  });

  factory GroupedTransaction.fromJson(Map<String, dynamic> json) {
    final amountCents = json['amount_cents'];
    final account = json['account'];
    return GroupedTransaction(
      id: json['id'].toString(),
      name: json['name']?.toString() ?? '',
      date: json['date']?.toString() ?? '',
      accountName: account is Map ? account['name']?.toString() ?? '' : '',
      amountCents: amountCents is int ? amountCents : 0,
      currency: json['currency']?.toString() ?? '',
    );
  }
}

/// Uncategorized transactions with the same merchant or name.
class CategorizeGroup {
  final String name;

  /// What a rule for this group looks for in transaction names.
  final String ruleText;
  final bool isIncome;

  /// Only the newest ones of a very large group.
  final List<GroupedTransaction> transactions;
  final int totalCount;

  /// Unsigned minor units of the whole group by currency.
  final Map<String, int> totals;

  const CategorizeGroup({
    required this.name,
    required this.ruleText,
    required this.isIncome,
    required this.transactions,
    required this.totalCount,
    required this.totals,
  });

  factory CategorizeGroup.fromJson(Map<String, dynamic> json) {
    final name = json['name']?.toString() ?? '';
    final totalCount = json['transactions_count'];
    final transactions =
        extractJsonObjectList(json, key: 'transactions').map(GroupedTransaction.fromJson).toList();
    return CategorizeGroup(
      name: name,
      ruleText: json['grouping_key']?.toString() ?? name,
      isIncome: json['transaction_type'] == 'income',
      transactions: transactions,
      totalCount: totalCount is int ? totalCount : transactions.length,
      totals: {
        for (final total in extractJsonObjectList(json, key: 'totals'))
          if (total['amount_cents'] case final int cents) total['currency'].toString(): cents,
      },
    );
  }

  Set<String> get ids => {for (final transaction in transactions) transaction.id};

  int get notShownCount => totalCount - transactions.length;

  /// Whether a rule with [ruleText] would find any of the transactions. A
  /// merchant's name need not be part of what the bank calls them.
  bool get isFoundByRule {
    String normalized(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
    final needle = normalized(ruleText);
    return transactions.any((transaction) => normalized(transaction.name).contains(needle));
  }

  CategorizeGroup without(Set<String> removedIds) {
    final removed = transactions.where((t) => removedIds.contains(t.id)).toList();
    if (removed.isEmpty) return this;

    int removedCents(String currency) => removed
        .where((t) => t.currency == currency)
        .fold(0, (sum, t) => sum + t.amountCents.abs());
    final remaining = {
      for (final MapEntry(key: currency, value: cents) in totals.entries)
        currency: cents - removedCents(currency),
    };
    return CategorizeGroup(
      name: name,
      ruleText: ruleText,
      isIncome: isIncome,
      transactions: transactions.where((t) => !removedIds.contains(t.id)).toList(),
      totalCount: totalCount - removed.length,
      totals: {
        for (final MapEntry(key: currency, value: cents) in remaining.entries)
          if (cents > 0) currency: cents,
      },
    );
  }
}

class CategorizeGroupsPage {
  final List<CategorizeGroup> groups;
  final bool hasMore;

  /// Transactions without a category in all groups.
  final int uncategorizedCount;

  /// Categories picked last, latest first.
  final List<String> recentCategoryIds;
  final bool canCreateRules;

  const CategorizeGroupsPage({
    required this.groups,
    required this.hasMore,
    required this.uncategorizedCount,
    required this.recentCategoryIds,
    required this.canCreateRules,
  });
}

class CategorizeOutcome {
  final Set<String> categorizedIds;

  /// Left alone, as they had changed since the group was loaded.
  final Set<String> skippedIds;
  final int uncategorizedCount;
  final String? ruleName;
  final bool hasRuleFailed;

  /// Null when nothing was categorized.
  final String? undoToken;

  const CategorizeOutcome({
    required this.categorizedIds,
    required this.skippedIds,
    required this.uncategorizedCount,
    required this.ruleName,
    required this.hasRuleFailed,
    required this.undoToken,
  });
}

class UndoOutcome {
  final Set<String> restoredIds;

  /// Left alone, as their category was changed again.
  final Set<String> skippedIds;

  /// The rule was edited since, so it stays.
  final bool isRuleKept;

  /// The rule has run before, so it can have categorized other transactions.
  final bool hadRuleRun;

  const UndoOutcome({
    required this.restoredIds,
    required this.skippedIds,
    required this.isRuleKept,
    required this.hadRuleRun,
  });
}

/// The web's Quick Categorize wizard.
class QuickCategorizeService {
  static const _path = '/api/v1/transactions/categorize';

  final ForkApiClient _api;

  QuickCategorizeService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// The largest groups after the first [offset] ones.
  ///
  /// @throws [ForkApiException]
  Future<CategorizeGroupsPage> fetchGroups({required String accessToken, int offset = 0}) async {
    final body = _object(
      await _api.get(_path, accessToken: accessToken, query: {'offset': '$offset'}),
    );
    if (body['groups'] is! List) throw const ForkApiException(200);
    return CategorizeGroupsPage(
      groups: extractJsonObjectList(body, key: 'groups').map(CategorizeGroup.fromJson).toList(),
      hasMore: body['has_more'] == true,
      uncategorizedCount: _count(body),
      recentCategoryIds: _strings(body['recent_category_ids']).toList(),
      canCreateRules: body['can_create_rules'] == true,
    );
  }

  /// The uncategorized transactions a rule with [ruleText] would find.
  ///
  /// @throws [ForkApiException]
  Future<CategorizeGroup> fetchMatches({
    required String accessToken,
    required String ruleText,
    required bool isIncome,
  }) async {
    final body = await _api.get(
      '$_path/matches',
      accessToken: accessToken,
      query: {'grouping_key': ruleText, 'transaction_type': _type(isIncome)},
    );
    return CategorizeGroup.fromJson(_object(body));
  }

  /// Also creates a rule when [ruleText] is given.
  ///
  /// @throws [ForkApiException]
  Future<CategorizeOutcome> categorize({
    required String accessToken,
    required String categoryId,
    required Set<String> transactionIds,
    required bool isIncome,
    String? ruleText,
  }) async {
    final body = _object(
      await _api.post(_path, accessToken: accessToken, body: {
        'categorization': {
          'category_id': categoryId,
          'transaction_ids': transactionIds.toList(),
          if (ruleText != null) ...{
            'create_rule': true,
            'grouping_key': ruleText,
            'transaction_type': _type(isIncome),
          },
        },
      }),
    );
    final rule = body['rule'];
    return CategorizeOutcome(
      categorizedIds: _strings(body['categorized_transaction_ids']).toSet(),
      skippedIds: _strings(body['skipped_transaction_ids']).toSet(),
      uncategorizedCount: _count(body),
      ruleName: rule is Map ? rule['name']?.toString() : null,
      hasRuleFailed: body['rule_failed'] == true,
      undoToken: body['undo_token']?.toString(),
    );
  }

  /// @throws [ForkApiException]
  Future<UndoOutcome> undo({required String accessToken, required String undoToken}) async {
    final body = _object(
      await _api.post('$_path/undo', accessToken: accessToken, body: {'undo_token': undoToken}),
    );
    return UndoOutcome(
      restoredIds: _strings(body['restored_transaction_ids']).toSet(),
      skippedIds: _strings(body['skipped_transaction_ids']).toSet(),
      isRuleKept: body['rule_kept'] == true,
      hadRuleRun: body['rule_had_run'] == true,
    );
  }

  static String _type(bool isIncome) => isIncome ? 'income' : 'expense';

  static Map<String, dynamic> _object(Object? body) {
    if (body is! Map<String, dynamic>) throw const ForkApiException(200);
    return body;
  }

  static int _count(Map<String, dynamic> body) {
    final count = body['uncategorized_count'];
    return count is int ? count : 0;
  }

  static Iterable<String> _strings(Object? list) => list is List ? list.whereType<String>() : const [];
}
