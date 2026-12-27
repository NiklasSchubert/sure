import 'package:http/http.dart' as http;

import '../models/transaction.dart';
import '../services/response_list_parser.dart';
import 'api/fork_api_client.dart';
import 'managed_merchant.dart';
import 'pending_duplicate_service.dart';

enum MerchantRuleKind {
  exact('exact'),
  startsWith('starts_with'),
  contains('contains');

  /// Its name in the API.
  final String apiName;

  const MerchantRuleKind(this.apiName);

  /// @throws [ForkApiException] for a kind only a newer app knows
  static MerchantRuleKind parse(Object? apiName) => values.firstWhere(
        (kind) => kind.apiName == apiName,
        orElse: () => throw const ForkApiException(200),
      );
}

/// A name that stands for [merchant] whenever a bank reports it.
class MerchantRule {
  final String id;
  final MerchantRuleKind kind;
  final String name;
  final ManagedMerchant merchant;

  /// Remembered when merchants were merged, not written by the user.
  final bool isFromMerge;

  const MerchantRule({
    required this.id,
    required this.kind,
    required this.name,
    required this.merchant,
    required this.isFromMerge,
  });

  factory MerchantRule.fromJson(Map<String, dynamic> json) {
    final merchant = json['merchant'];
    if (merchant is! Map) throw const ForkApiException(200);
    return MerchantRule(
      id: json['id'].toString(),
      kind: MerchantRuleKind.parse(json['match_kind']),
      name: json['name']?.toString() ?? '',
      merchant: ManagedMerchant.fromJson(merchant.cast<String, dynamic>()),
      isFromMerge: json['origin'] == 'merge',
    );
  }
}

typedef MerchantRules = ({List<MerchantRule> rules, bool canChange});

/// What the rule form saves.
typedef MerchantRuleDraft = ({MerchantRuleKind kind, String name, String merchantId});

/// What a rule means for transactions that are already there.
class MerchantRulePreview {
  /// How many the rule would change.
  final int matchingCount;

  /// How many have their merchant because of the rule.
  final int matchedCount;

  /// The newest of those it would change, with their current merchant.
  final List<({MergeSide transaction, String? merchantName})> transactions;

  const MerchantRulePreview({
    required this.matchingCount,
    required this.matchedCount,
    required this.transactions,
  });

  factory MerchantRulePreview.fromJson(Map<String, dynamic> json) => MerchantRulePreview(
        matchingCount: _count(json['matching_count']),
        matchedCount: _count(json['matched_count']),
        transactions: [
          for (final row in extractJsonObjectList(json, key: 'transactions'))
            (transaction: MergeSide.fromJson(row), merchantName: row['merchant_name']?.toString()),
        ],
      );
}

/// Why a transaction got its merchant automatically.
class MerchantMatch {
  final MerchantRuleKind kind;
  final String name;

  /// Null when only the name of the transaction matched.
  final String? replacedMerchant;

  /// What [replacedMerchant] was merged into, when the rule matched that name.
  final String? mergedInto;
  final bool canUndo;

  const MerchantMatch({
    required this.kind,
    required this.name,
    required this.replacedMerchant,
    required this.mergedInto,
    required this.canUndo,
  });

  /// Null when the merchant was not matched.
  static MerchantMatch? tryParse(Map<String, dynamic> json) {
    final match = json['merchant_match'];
    if (match is! Map) return null;
    return MerchantMatch(
      kind: MerchantRuleKind.parse(match['match_kind']),
      name: match['name']?.toString() ?? '',
      replacedMerchant: match['original_merchant_name']?.toString(),
      mergedInto: match['via_merchant_name']?.toString(),
      canUndo: json['can_undo'] == true,
    );
  }
}

int _count(Object? count) => count is int ? count : throw const ForkApiException(200);

/// Every method throws [ForkApiException].
class MerchantRuleService {
  static const _path = '/api/v1/merchant_aliases';

  final ForkApiClient _api;

  MerchantRuleService({http.Client? client}) : _api = ForkApiClient(client: client);

  Future<MerchantRules> fetchAll({required String accessToken}) async {
    final body = _object(await _api.get(_path, accessToken: accessToken));
    final rules = extractJsonObjectList(body, key: 'merchant_aliases');
    return (
      rules: rules.map(MerchantRule.fromJson).toList(),
      canChange: body['can_change'] == true,
    );
  }

  Future<MerchantRule> create({
    required String accessToken,
    required MerchantRuleDraft draft,
  }) async {
    final created = await _api.post(_path, accessToken: accessToken, body: _toJson(draft));
    return MerchantRule.fromJson(_object(created));
  }

  Future<MerchantRule> update({
    required String accessToken,
    required String id,
    required MerchantRuleDraft draft,
  }) async {
    final updated = await _api.patch(_pathOf(id), accessToken: accessToken, body: _toJson(draft));
    return MerchantRule.fromJson(_object(updated));
  }

  /// [undoesMatches] also gives the matched transactions their previous
  /// merchants back.
  Future<void> delete({
    required String accessToken,
    required String id,
    required bool undoesMatches,
  }) =>
      _api.delete(
        _pathOf(id),
        accessToken: accessToken,
        query: {if (undoesMatches) 'undo': 'true'},
      );

  Future<MerchantRulePreview> preview({required String accessToken, required String id}) async {
    final body = await _api.get(_transactionsPathOf(id), accessToken: accessToken);
    return MerchantRulePreview.fromJson(_object(body));
  }

  /// Returns how many transactions changed.
  Future<int> apply({required String accessToken, required String id}) async =>
      _changedCount(await _api.post(_transactionsPathOf(id), accessToken: accessToken));

  /// Returns how many transactions changed.
  Future<int> undo({required String accessToken, required String id}) async =>
      _changedCount(await _api.delete(_transactionsPathOf(id), accessToken: accessToken));

  Future<MerchantMatch?> fetchMatch({
    required String accessToken,
    required String transactionId,
  }) async {
    final body = await _api.get(_matchPathOf(transactionId), accessToken: accessToken);
    return MerchantMatch.tryParse(_object(body));
  }

  /// Returns the transaction as it is now.
  Future<Transaction> undoMatch({
    required String accessToken,
    required String transactionId,
  }) async {
    final body = await _api.delete(_matchPathOf(transactionId), accessToken: accessToken);
    return Transaction.fromJson(_object(body));
  }

  static String _pathOf(String id) => '$_path/${Uri.encodeComponent(id)}';

  static String _transactionsPathOf(String id) => '${_pathOf(id)}/existing_transactions';

  static String _matchPathOf(String transactionId) =>
      '/api/v1/transactions/${Uri.encodeComponent(transactionId)}/merchant_match';

  static Map<String, dynamic> _toJson(MerchantRuleDraft draft) => {
        'merchant_alias': {
          'match_kind': draft.kind.apiName,
          'name': draft.name,
          'merchant_id': draft.merchantId,
        },
      };

  static int _changedCount(Object? body) => _count(_object(body)['changed_count']);

  static Map<String, dynamic> _object(Object? body) {
    if (body is! Map<String, dynamic>) throw const ForkApiException(200);
    return body;
  }
}
