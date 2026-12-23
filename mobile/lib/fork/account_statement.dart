import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';
import 'phone_files.dart';

typedef StatementAccount = ({String id, String name});

class AccountStatement {
  final String id;
  final String filename;
  final int byteSize;
  final bool isRejected;
  final DateTime? periodStart;
  final DateTime? periodEnd;
  final String? currency;

  /// Decimal text, as the server writes it.
  final String? openingBalance;
  final String? closingBalance;
  final StatementAccount? account;
  final StatementAccount? suggestedAccount;

  const AccountStatement({
    required this.id,
    required this.filename,
    required this.byteSize,
    this.isRejected = false,
    this.periodStart,
    this.periodEnd,
    this.currency,
    this.openingBalance,
    this.closingBalance,
    this.account,
    this.suggestedAccount,
  });

  factory AccountStatement.fromJson(Map<String, dynamic> json) => AccountStatement(
        id: json['id'].toString(),
        filename: json['filename'].toString(),
        byteSize: json['byte_size'] as int,
        isRejected: json['review_status'] == 'rejected',
        periodStart: DateTime.tryParse(json['period_start_on']?.toString() ?? ''),
        periodEnd: DateTime.tryParse(json['period_end_on']?.toString() ?? ''),
        currency: json['currency']?.toString(),
        openingBalance: json['opening_balance']?.toString(),
        closingBalance: json['closing_balance']?.toString(),
        account: _account(json['account']),
        suggestedAccount: _account(json['suggested_account']),
      );

  static StatementAccount? _account(Object? json) =>
      json is Map ? (id: json['id'].toString(), name: json['name'].toString()) : null;
}

/// Every method throws [ForkApiException].
class AccountStatementService {
  static const maxMegabytes = 25;
  static const maxBytes = maxMegabytes * 1024 * 1024;

  /// By extension, as the server insists that the two agree.
  static final contentTypes = {
    '.pdf': http.MediaType('application', 'pdf'),
    '.csv': http.MediaType('text', 'csv'),
    '.xlsx': http.MediaType('application', 'vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
  };
  static const _path = '/api/v1/account_statements';

  final ForkApiClient _api;

  AccountStatementService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// The latest upload first.
  Future<List<AccountStatement>> fetchAll({required String accessToken}) async {
    final all = await _api.getAllPages(_path, accessToken: accessToken, key: 'data');
    return all.map(AccountStatement.fromJson).toList();
  }

  /// A file that is already there is not stored again.
  ///
  /// @throws [TransferCancelledException]
  Future<({AccountStatement statement, bool isDuplicate})> upload({
    required String accessToken,
    required PickedFile picked,
    required String? accountId,
    required TransferProgress onProgress,
    required TransferCancellation cancellation,
  }) async {
    final body = await _api.upload(
      _path,
      accessToken: accessToken,
      file: picked.file,
      filename: picked.name,
      contentType: contentTypes[picked.extension],
      fields: {if (accountId != null) 'account_id': accountId},
      onProgress: onProgress,
      cancellation: cancellation,
    );
    final meta = body is Map ? body['meta'] : null;
    return (statement: _parse(body), isDuplicate: meta is Map && meta['duplicate'] == true);
  }

  Future<AccountStatement> link({
    required String accessToken,
    required String id,
    required String accountId,
  }) =>
      _change(accessToken, id, 'link', body: {'account_id': accountId});

  Future<AccountStatement> unlink({required String accessToken, required String id}) =>
      _change(accessToken, id, 'unlink');

  Future<AccountStatement> rejectSuggestion({required String accessToken, required String id}) =>
      _change(accessToken, id, 'reject');

  Future<void> delete({required String accessToken, required String id}) =>
      _api.delete(_pathOf(id), accessToken: accessToken);

  Future<AccountStatement> _change(
    String accessToken,
    String id,
    String action, {
    Map<String, dynamic>? body,
  }) async =>
      _parse(await _api.patch('${_pathOf(id)}/$action', accessToken: accessToken, body: body));

  static String _pathOf(String id) => '$_path/${Uri.encodeComponent(id)}';

  static AccountStatement _parse(Object? body) {
    final data = body is Map ? body['data'] : null;
    if (data is! Map<String, dynamic>) throw const ForkApiException(200);
    return AccountStatement.fromJson(data);
  }
}
