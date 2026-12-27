import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';
import 'transfer_service.dart';

/// Two transactions the server took for one transfer, waiting for an answer.
class AutomaticMatch {
  final String id;
  final TransferSide outflow;
  final TransferSide inflow;

  /// Whether the user may change both accounts.
  final bool canAnswer;

  const AutomaticMatch({
    required this.id,
    required this.outflow,
    required this.inflow,
    required this.canAnswer,
  });

  factory AutomaticMatch.fromJson(Map<String, dynamic> json) => AutomaticMatch(
        id: json['id'].toString(),
        outflow: _side(json['outflow_transaction']),
        inflow: _side(json['inflow_transaction']),
        canAnswer: json['can_answer'] == true,
      );

  static TransferSide _side(Object? json) {
    if (json is! Map<String, dynamic>) throw const ForkApiException(200);
    return TransferSide.fromJson(json);
  }
}

class TransferReview {
  /// Whether the server looks for transfers on every sync.
  final bool isMatchingOn;
  final bool canSwitchMatching;
  final List<AutomaticMatch> matches;

  const TransferReview({
    required this.isMatchingOn,
    required this.canSwitchMatching,
    required this.matches,
  });
}

/// Named as in the API.
enum MatchAnswer { confirmed, rejected }

/// The automatic matches of the whole family, and the switch for matching.
class TransferReviewService {
  static const _path = '/api/v1/transfer_review';

  final ForkApiClient _api;

  TransferReviewService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// @throws [ForkApiException]
  Future<TransferReview> fetch({required String accessToken}) async {
    final settings = await _api.get(_path, accessToken: accessToken, query: {'per_page': '1'});
    if (settings is! Map || settings['enabled'] is! bool) throw const ForkApiException(200);
    final matches = await _api.getAllPages(_path, accessToken: accessToken, key: 'transfers');
    return TransferReview(
      isMatchingOn: settings['enabled'] == true,
      canSwitchMatching: settings['can_switch'] == true,
      matches: matches.map(AutomaticMatch.fromJson).toList(),
    );
  }

  /// Returns how many were answered. Someone else can have been faster.
  ///
  /// @throws [ForkApiException]
  Future<int> answer(
    MatchAnswer answer, {
    required String accessToken,
    required Set<String> matchIds,
  }) async {
    final body = await _api.post(
      _path,
      accessToken: accessToken,
      body: {'status': answer.name, 'transfer_ids': matchIds.toList()},
    );
    final count = body is Map ? body['answered_count'] : null;
    if (count is! int) throw const ForkApiException(200);
    return count;
  }

  /// Off also removes the matches that wait for an answer.
  ///
  /// @throws [ForkApiException]
  Future<void> switchMatching({required String accessToken, required bool isOn}) async {
    await _api.patch(_path, accessToken: accessToken, body: {'enabled': isOn});
  }
}
