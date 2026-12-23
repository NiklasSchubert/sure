import 'package:http/http.dart' as http;

import '../services/response_list_parser.dart';
import 'api/fork_api_client.dart';

enum ValuationKind { update, openingBalance, currentBalance }

/// What an account was worth on a day, as entered or reported.
class AccountValuation {
  final String id;
  final DateTime date;

  /// Decimal in major units, like every amount here.
  final String amount;
  final String currency;
  final ValuationKind kind;
  final String notes;

  const AccountValuation({
    required this.id,
    required this.date,
    required this.amount,
    required this.currency,
    required this.kind,
    required this.notes,
  });

  factory AccountValuation.fromJson(Map<String, dynamic> json) => AccountValuation(
        id: json['id'].toString(),
        date: DateTime.parse(json['date'].toString()),
        amount: json['amount'].toString(),
        currency: json['currency'].toString(),
        kind: valuationKind(json['kind']),
        notes: json['notes']?.toString() ?? '',
      );

  AccountValuation changedTo(ValuationDraft draft) => AccountValuation(
        id: id,
        date: draft.date,
        amount: draft.amount,
        currency: currency,
        kind: kind,
        notes: draft.notes,
      );
}

ValuationKind valuationKind(Object? name) => switch (name) {
      'opening_anchor' => ValuationKind.openingBalance,
      'current_anchor' => ValuationKind.currentBalance,
      _ => ValuationKind.update,
    };

class ValuationDraft {
  final DateTime date;
  final String amount;
  final String notes;

  const ValuationDraft({required this.date, required this.amount, required this.notes});
}

class ValuationPage {
  final String balance;
  final String currency;
  final bool canEdit;
  final bool canAdd;
  final List<AccountValuation> valuations;
  final int totalPages;

  const ValuationPage({
    required this.balance,
    required this.currency,
    required this.canEdit,
    required this.canAdd,
    required this.valuations,
    required this.totalPages,
  });
}

/// What the account would be worth once a draft is saved.
class ValuationPreview {
  final String newBalance;
  final String? oldBalance;

  /// Both only for investment accounts.
  final String? holdingsValue;
  final String? cashBalance;

  /// The entry of the same date that saving overwrites.
  final ({ValuationKind kind, String amount})? replaced;

  const ValuationPreview({
    required this.newBalance,
    required this.oldBalance,
    required this.holdingsValue,
    required this.cashBalance,
    required this.replaced,
  });
}

String isoDate(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-$month-$day';
}

/// @throws [ForkApiException] when it is not an object
Map<String, dynamic> requireJsonObject(Object? body) {
  if (body is! Map<String, dynamic>) throw const ForkApiException(200);
  return body;
}

int totalPagesOf(Map<String, dynamic> body) {
  final pagination = body['pagination'];
  final totalPages = pagination is Map ? pagination['total_pages'] : null;
  return totalPages is int ? totalPages : 1;
}

/// Every method throws [ForkApiException].
class ValuationService {
  final ForkApiClient _api;

  ValuationService({http.Client? client}) : _api = ForkApiClient(client: client);

  Future<ValuationPage> fetchPage({
    required String accessToken,
    required String accountId,
    int page = 1,
  }) async {
    final body = requireJsonObject(
      await _api.get(_accountPath(accountId), accessToken: accessToken, query: {'page': '$page'}),
    );
    final account = requireJsonObject(body['account']);
    return ValuationPage(
      balance: account['balance'].toString(),
      currency: account['currency'].toString(),
      canEdit: account['can_edit'] == true,
      canAdd: account['can_add'] == true,
      valuations: extractJsonObjectList(body, key: 'valuations').map(AccountValuation.fromJson).toList(),
      totalPages: totalPagesOf(body),
    );
  }

  /// Saves nothing. [valuationId] is the one [draft] changes, null for a new one.
  Future<ValuationPreview> preview({
    required String accessToken,
    required String accountId,
    required ValuationDraft draft,
    String? valuationId,
  }) async {
    final body = requireJsonObject(
      await _api.post(
        '${_accountPath(accountId)}/preview',
        accessToken: accessToken,
        body: {
          'valuation': {
            'amount': draft.amount,
            'date': isoDate(draft.date),
            if (valuationId != null) 'valuation_id': valuationId,
          },
        },
      ),
    );
    final replaced = body['replaces'];
    return ValuationPreview(
      newBalance: body['new_balance'].toString(),
      oldBalance: body['old_balance']?.toString(),
      holdingsValue: body['holdings_value']?.toString(),
      cashBalance: body['cash_balance']?.toString(),
      replaced: replaced is Map
          ? (kind: valuationKind(replaced['kind']), amount: replaced['amount'].toString())
          : null,
    );
  }

  Future<void> create({
    required String accessToken,
    required String accountId,
    required ValuationDraft draft,
  }) {
    return _api.post(
      _path,
      accessToken: accessToken,
      body: {
        'valuation': {
          'account_id': accountId,
          'amount': draft.amount,
          'date': isoDate(draft.date),
          // An empty one would clear those of an update it overwrites
          if (draft.notes.isNotEmpty) 'notes': draft.notes,
        },
      },
    );
  }

  Future<void> update({
    required String accessToken,
    required String id,
    required ValuationDraft draft,
    required bool changesBalance,
  }) {
    return _api.patch(
      _entryPath(id),
      accessToken: accessToken,
      body: {
        'valuation': {
          if (changesBalance) ...{'amount': draft.amount, 'date': isoDate(draft.date)},
          'notes': draft.notes,
        },
      },
    );
  }

  Future<void> delete({required String accessToken, required String id}) =>
      _api.delete(_entryPath(id), accessToken: accessToken);

  static const _path = '/api/v1/valuations';

  static String _entryPath(String id) => '$_path/${Uri.encodeComponent(id)}';

  static String _accountPath(String accountId) =>
      '/api/v1/accounts/${Uri.encodeComponent(accountId)}/valuations';
}
