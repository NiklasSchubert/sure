import 'package:http/http.dart' as http;

import '../services/response_list_parser.dart';
import 'api/fork_api_client.dart';
import 'budget_period_name.dart';

/// A budget that is not set up yet and the earlier one it could be copied from.
class BudgetCopyOption {
  static const _household = 'household';

  /// Null while the month has no budget at all.
  final String? targetId;
  final BudgetPeriodName targetName;
  final BudgetPeriodName sourceName;

  /// Null for the household budget.
  final String? ownerName;

  /// As the API expects it.
  final String owner;

  const BudgetCopyOption._({
    required this.targetId,
    required this.targetName,
    required this.sourceName,
    required this.ownerName,
    required this.owner,
  });

  factory BudgetCopyOption.fromJson(Map<String, dynamic> json) {
    final target = json['target'];
    final source = json['source'];
    final owner = json['owner'];
    return BudgetCopyOption._(
      targetId: target is Map ? target['id']?.toString() : null,
      targetName: BudgetPeriodName.fromJson(target),
      sourceName: BudgetPeriodName.fromJson(source),
      ownerName: owner is Map ? owner['name']?.toString() : null,
      owner: owner is Map ? owner['id']?.toString() ?? '' : _household,
    );
  }
}

class BudgetCopyOptions {
  final List<BudgetCopyOption> all;

  /// Whether a month can have several budgets, so that the owner matters.
  final bool hasPersonalBudgets;

  const BudgetCopyOptions({this.all = const [], this.hasPersonalBudgets = false});

  /// Leaves out other budgets the month has already, which the user can open.
  BudgetCopyOptions besides(String? shownBudgetId) => BudgetCopyOptions(
        all: all.where((o) => o.targetId == null || o.targetId == shownBudgetId).toList(),
        hasPersonalBudgets: hasPersonalBudgets,
      );
}

/// A [month] is the one a budget period starts in.
class BudgetCopyService {
  static const _path = '/api/v1/budget_copies';

  final ForkApiClient _api;

  BudgetCopyService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// @throws [ForkApiException]
  Future<BudgetCopyOptions> fetchOptions({
    required String accessToken,
    required DateTime month,
  }) async {
    final body = await _api.get(_path, accessToken: accessToken, query: {'month': _format(month)});
    return BudgetCopyOptions(
      all: extractJsonObjectList(body, key: 'budget_copies').map(BudgetCopyOption.fromJson).toList(),
      hasPersonalBudgets: body is Map && body['personal_budgets'] == true,
    );
  }

  /// The id of the budget that is set up now.
  ///
  /// @throws [ForkApiException] with the code `already_initialized` when it
  /// was before
  Future<String?> copy({
    required String accessToken,
    required DateTime month,
    required BudgetCopyOption option,
  }) async {
    final budget = await _api.post(
      _path,
      accessToken: accessToken,
      body: {
        'budget_copy': {'month': _format(month), 'owner': option.owner},
      },
    );
    return budget is Map ? budget['id']?.toString() : null;
  }

  static String _format(DateTime month) =>
      '${month.year.toString().padLeft(4, '0')}-${month.month.toString().padLeft(2, '0')}';
}
