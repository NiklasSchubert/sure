import 'package:http/http.dart' as http;

import '../services/api_config.dart';
import 'api/fork_api_client.dart';
import 'app_language.dart';
import 'phone_files.dart';
import 'strings/server_texts.dart';

/// Decimal text without a sign, as the server writes it.
typedef ImportMoney = ({String amount, String currency});
typedef ImportTotals = ({ImportMoney income, ImportMoney expenses});

/// [id] is null for an account the import creates.
typedef ImportAccount = ({String? id, String name, int transactionsCount});
typedef ImportSample = ({
  DateTime date,
  String name,
  ImportMoney amount,
  bool isIncome,
  String? accountName,
  String? categoryName,
});

class ImportPreview {
  final DateTime startDate;
  final DateTime endDate;

  /// One per currency.
  final List<ImportTotals> totals;
  final List<ImportAccount> accounts;

  /// Rows merged into a transaction that is already there.
  final int updatedCount;

  /// Rows added a second time, because the transaction that is already there
  /// came from a bank connection or belongs to a split.
  final int doubledCount;
  final List<String> newCategories;
  final List<String> newTags;
  final List<ImportSample> samples;

  const ImportPreview({
    required this.startDate,
    required this.endDate,
    required this.totals,
    required this.accounts,
    required this.updatedCount,
    required this.doubledCount,
    required this.newCategories,
    required this.newTags,
    required this.samples,
  });

  factory ImportPreview.fromJson(Map<String, dynamic> json) => ImportPreview(
        startDate: DateTime.parse(json['start_date'].toString()),
        endDate: DateTime.parse(json['end_date'].toString()),
        totals: [
          for (final total in _maps(json['totals']))
            (income: _money(total['income']), expenses: _money(total['expenses'])),
        ],
        accounts: [
          for (final account in _maps(json['accounts']))
            (
              id: account['id']?.toString(),
              name: account['name'].toString(),
              transactionsCount: account['transactions_count'] as int,
            ),
        ],
        updatedCount: json['updated_transactions_count'] as int,
        doubledCount: json['doubled_transactions_count'] as int,
        newCategories: _strings(json['new_categories']),
        newTags: _strings(json['new_tags']),
        samples: [
          for (final sample in _maps(json['sample_transactions']))
            (
              date: DateTime.parse(sample['date'].toString()),
              name: sample['name'].toString(),
              amount: _money(sample['amount']),
              isIncome: sample['income'] == true,
              accountName: sample['account_name']?.toString(),
              categoryName: sample['category_name']?.toString(),
            ),
        ],
      );

  static Iterable<Map<dynamic, dynamic>> _maps(Object? list) =>
      list is List ? list.whereType<Map<dynamic, dynamic>>() : const [];

  static List<String> _strings(Object? list) =>
      list is List ? [for (final entry in list) entry.toString()] : const [];

  static ImportMoney _money(Object? json) => switch (json) {
        {'amount': final String amount, 'currency': final String currency} => (
            amount: amount,
            currency: currency,
          ),
        _ => throw const FormatException('Not an amount'),
      };
}

class ImportResult {
  final int newTransactionsCount;
  final DateTime? startDate;
  final Set<String> accountIds;

  const ImportResult({
    required this.newTransactionsCount,
    required this.startDate,
    required this.accountIds,
  });

  factory ImportResult.fromJson(Map<String, dynamic> json) => ImportResult(
        newTransactionsCount: json['new_transactions_count'] as int,
        startDate: DateTime.tryParse(json['start_date']?.toString() ?? ''),
        accountIds: ImportPreview._strings(json['account_ids']).toSet(),
      );
}

enum ImportStatus {
  pending,
  importing,
  complete,
  failed,
  reverting,
  revertFailed;

  static ImportStatus parse(Object? status) => switch (status) {
        'pending' => pending,
        'importing' => importing,
        'complete' => complete,
        'failed' => failed,
        'reverting' => reverting,
        'revert_failed' => revertFailed,
        _ => throw FormatException('Unknown import status $status'),
      };
}

/// A transaction import as the list shows it.
class ImportSummary {
  final String id;
  final ImportStatus status;
  final DateTime createdAt;
  final int transactionsCount;

  const ImportSummary({
    required this.id,
    required this.status,
    required this.createdAt,
    required this.transactionsCount,
  });

  factory ImportSummary.fromListJson(Map<String, dynamic> json) => ImportSummary(
        id: json['id'].toString(),
        status: ImportStatus.parse(json['status']),
        createdAt: DateTime.parse(json['created_at'].toString()).toLocal(),
        transactionsCount: json['rows_count'] as int? ?? 0,
      );
}

class AutomaticImport extends ImportSummary {
  final String? error;
  final bool isPublishable;

  /// Also true when the import failed only after its transactions were saved.
  final bool isDataCommitted;
  final ImportPreview? preview;
  final ImportResult? result;

  const AutomaticImport({
    required super.id,
    required super.status,
    required super.createdAt,
    required super.transactionsCount,
    this.error,
    this.isPublishable = false,
    this.isDataCommitted = false,
    this.preview,
    this.result,
  });

  factory AutomaticImport.fromJson(Map<String, dynamic> json) {
    final preview = json['preview'];
    final result = json['result'];
    return AutomaticImport(
      id: json['id'].toString(),
      status: ImportStatus.parse(json['status']),
      createdAt: DateTime.parse(json['created_at'].toString()).toLocal(),
      transactionsCount: json['transactions_count'] as int,
      error: serverMessage(appLocale, json['error']?.toString()),
      isPublishable: json['publishable'] == true,
      isDataCommitted: json['data_committed'] == true,
      preview: preview is Map<String, dynamic> ? ImportPreview.fromJson(preview) : null,
      result: result is Map<String, dynamic> ? ImportResult.fromJson(result) : null,
    );
  }
}

/// Transaction imports that need no choices. Every method throws
/// [ForkApiException].
class AutomaticImportService {
  static const maxMegabytes = 10;
  static const maxBytes = maxMegabytes * 1024 * 1024;
  static const _path = '/api/v1/automatic_imports';
  static const _listedCount = 20;

  final ForkApiClient _api;

  AutomaticImportService({http.Client? client}) : _api = ForkApiClient(client: client);

  static Uri get newImportPage => Uri.parse('${ApiConfig.baseUrl}/imports/new');
  static Uri pageOf(String id) =>
      Uri.parse('${ApiConfig.baseUrl}/imports/${Uri.encodeComponent(id)}');

  /// The latest ones, the newest first.
  Future<List<ImportSummary>> fetchLatest({required String accessToken}) async {
    final body = await _api.get(
      '/api/v1/imports',
      accessToken: accessToken,
      query: {'type': 'TransactionImport', 'per_page': '$_listedCount'},
    );
    final data = body is Map ? body['data'] : null;
    if (data is! List) throw const ForkApiException(200);
    return data.whereType<Map<String, dynamic>>().map(ImportSummary.fromListJson).toList();
  }

  Future<AutomaticImport> fetch({required String accessToken, required String id}) async =>
      _parse(await _api.get(_pathOf(id), accessToken: accessToken));

  /// Imports nothing yet. The same file gives the same import again.
  ///
  /// @throws [TransferCancelledException]
  Future<AutomaticImport> upload({
    required String accessToken,
    required PickedFile picked,
    required String? accountId,
    required TransferProgress onProgress,
    required TransferCancellation cancellation,
  }) async =>
      _parse(await _api.upload(
        _path,
        accessToken: accessToken,
        file: picked.file,
        filename: picked.name,
        contentType: http.MediaType('text', 'csv'),
        fields: {if (accountId != null) 'account_id': accountId},
        onProgress: onProgress,
        cancellation: cancellation,
      ));

  /// Safe to repeat.
  Future<AutomaticImport> publish({required String accessToken, required String id}) async =>
      _parse(await _api.post('${_pathOf(id)}/publish', accessToken: accessToken));

  Future<void> discard({required String accessToken, required String id}) =>
      _api.delete(_pathOf(id), accessToken: accessToken);

  static String _pathOf(String id) => '$_path/${Uri.encodeComponent(id)}';

  static AutomaticImport _parse(Object? body) {
    final data = body is Map ? body['data'] : null;
    if (data is! Map<String, dynamic>) throw const ForkApiException(200);
    return AutomaticImport.fromJson(data);
  }
}
