import 'package:http/http.dart' as http;

import '../services/api_config.dart';
import 'api/fork_api_client.dart';
import 'app_language.dart';
import 'paged_entries.dart';
import 'phone_files.dart';
import 'strings/server_texts.dart';

/// Decimal text without a sign, as the server writes it.
typedef ImportMoney = ({String amount, String currency});
typedef ImportTotals = ({ImportMoney income, ImportMoney expenses});

/// [id] is null for an account the import creates, and for one that [isHidden]
/// from the user, which has the name of the file, if any.
typedef ImportAccount = ({String? id, String name, bool isHidden, int transactionsCount});

/// What undoing an import removes. The [entries] of its [accounts] go with them,
/// whoever added them.
typedef ImportRevertCounts = ({int transactions, int accounts, int entries});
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
              name: account['name']?.toString() ?? '',
              isHidden: account['hidden'] == true,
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

  static const unknown = ImportResult(newTransactionsCount: 0, startDate: null, accountIds: {});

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

/// An import as the list shows it.
class ImportSummary {
  final String id;

  /// The server's name of its kind.
  final String type;
  final ImportStatus status;
  final DateTime createdAt;

  /// For other kinds than transactions, their rows.
  final int transactionsCount;

  const ImportSummary({
    required this.id,
    this.type = transactionImport,
    required this.status,
    required this.createdAt,
    required this.transactionsCount,
  });

  static const transactionImport = 'TransactionImport';

  factory ImportSummary.fromListJson(Map<String, dynamic> json) => ImportSummary(
        id: json['id'].toString(),
        type: json['type']?.toString() ?? transactionImport,
        status: ImportStatus.parse(json['status']),
        createdAt: DateTime.parse(json['created_at'].toString()).toLocal(),
        transactionsCount: json['rows_count'] as int? ?? 0,
      );
}

/// What the user can do with an import in its present state.
class ImportPermissions {
  final bool canChange;
  final bool canPublish;
  final bool canRevert;
  final bool canDelete;

  /// Whether to give up on a job that got lost.
  final bool canCancel;

  const ImportPermissions({
    this.canChange = false,
    this.canPublish = false,
    this.canRevert = false,
    this.canDelete = false,
    this.canCancel = false,
  });

  factory ImportPermissions.fromJson(Map<String, dynamic> json) => ImportPermissions(
        canChange: json['change'] == true,
        canPublish: json['publish'] == true,
        canRevert: json['revert'] == true,
        canDelete: json['delete'] == true,
        canCancel: json['cancel'] == true,
      );
}

class AutomaticImport extends ImportSummary {
  final String? error;
  final bool isPublishable;

  /// Whether its questions can be asked here and not only on the web.
  final bool isSupported;

  /// Also true when the import failed only after its transactions were saved.
  final bool isDataCommitted;
  final ImportPermissions permissions;

  /// Only for transactions.
  final ImportPreview? preview;

  /// How many records of each kind it creates.
  final Map<String, int> counts;
  final ImportResult? result;

  /// Null before anything was saved.
  final ImportRevertCounts? revertCounts;

  const AutomaticImport({
    required super.id,
    super.type,
    required super.status,
    required super.createdAt,
    required super.transactionsCount,
    this.error,
    this.isPublishable = false,
    this.isSupported = false,
    this.isDataCommitted = false,
    this.permissions = const ImportPermissions(),
    this.preview,
    this.counts = const {},
    this.result,
    this.revertCounts,
  });

  factory AutomaticImport.fromJson(Map<String, dynamic> json) {
    final preview = json['preview'];
    final result = json['result'];
    final counts = json['counts'];
    final permissions = json['permissions'];
    final revertCounts = json['revert_counts'];
    final status = ImportStatus.parse(json['status']);
    final isDataCommitted = json['data_committed'] == true;
    final isWaiting = status == ImportStatus.pending || status == ImportStatus.failed;
    return AutomaticImport(
      id: json['id'].toString(),
      type: json['type']?.toString() ?? ImportSummary.transactionImport,
      status: status,
      createdAt: DateTime.parse(json['created_at'].toString()).toLocal(),
      transactionsCount: json['transactions_count'] as int,
      error: serverMessage(appLocale, json['error']?.toString()),
      isPublishable: json['publishable'] == true,
      isSupported: json['supported'] == true,
      isDataCommitted: isDataCommitted,
      permissions: permissions is Map<String, dynamic>
          ? ImportPermissions.fromJson(permissions)
          // Older servers only know these
          : ImportPermissions(canPublish: true, canDelete: isWaiting && !isDataCommitted),
      preview: preview is Map<String, dynamic> ? ImportPreview.fromJson(preview) : null,
      counts: {
        if (counts is Map)
          for (final MapEntry(:key, :value) in counts.entries)
            if (value is int) key.toString(): value,
      },
      result: result is Map<String, dynamic> ? ImportResult.fromJson(result) : null,
      revertCounts: revertCounts is Map
          ? (
              transactions: revertCounts['transactions'] as int,
              accounts: revertCounts['accounts'] as int,
              entries: revertCounts['entries_in_accounts'] as int,
            )
          : null,
    );
  }
}

/// Uploads transactions that need no choices, publishes and undoes imports of any
/// kind. Every method throws [ForkApiException].
class AutomaticImportService {
  static const maxMegabytes = 10;
  static const maxBytes = maxMegabytes * 1024 * 1024;
  static const _automaticPath = '/api/v1/automatic_imports';
  static const _path = '/api/v1/imports';
  static const _listedCount = 20;

  final ForkApiClient _api;

  AutomaticImportService({http.Client? client}) : _api = ForkApiClient(client: client);

  static Uri get newImportPage => Uri.parse('${ApiConfig.baseUrl}/imports/new');
  static Uri pageOf(String id) =>
      Uri.parse('${ApiConfig.baseUrl}/imports/${Uri.encodeComponent(id)}');

  /// The newest first.
  Future<EntryPage<ImportSummary, void>> fetchPage({
    required String accessToken,
    required int page,
  }) async {
    final body = await _api.get(
      _path,
      accessToken: accessToken,
      query: {'page': '$page', 'per_page': '$_listedCount'},
    );
    final data = body is Map ? body['data'] : null;
    final meta = body is Map ? body['meta'] : null;
    if (data is! List) throw const ForkApiException(200);
    final totalPages = meta is Map ? meta['total_pages'] : null;
    return (
      entries: data.whereType<Map<String, dynamic>>().map(ImportSummary.fromListJson).toList(),
      totalPages: totalPages is int ? totalPages : page,
      overview: null,
    );
  }

  Future<AutomaticImport> fetch({required String accessToken, required String id}) async =>
      _parse(await _orAsAutomatic(
        () => _api.get('${pathOf(id)}/overview', accessToken: accessToken),
        () => _api.get(_automaticPathOf(id), accessToken: accessToken),
      ));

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
        _automaticPath,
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
      _parse(await _orAsAutomatic(
        () => _api.post('${pathOf(id)}/publish', accessToken: accessToken),
        () => _api.post('${_automaticPathOf(id)}/publish', accessToken: accessToken),
      ));

  /// Removes what the import added.
  Future<AutomaticImport> revert({required String accessToken, required String id}) async =>
      _parse(await _api.post('${pathOf(id)}/revert', accessToken: accessToken));

  /// Gives up on a job that got lost.
  Future<AutomaticImport> cancel({required String accessToken, required String id}) async =>
      _parse(await _api.post('${pathOf(id)}/cancel', accessToken: accessToken));

  Future<void> discard({required String accessToken, required String id}) => _orAsAutomatic(
        () => _api.delete(pathOf(id), accessToken: accessToken),
        () => _api.delete(_automaticPathOf(id), accessToken: accessToken),
      );

  /// Older servers only have [automatic], for transactions.
  static Future<Object?> _orAsAutomatic(
    Future<Object?> Function() request,
    Future<Object?> Function() automatic,
  ) async {
    try {
      return await request();
    } on ForkApiException catch (e) {
      final lacksEndpoint = e.statusCode == 404 && e.errorCode != 'record_not_found';
      if (!lacksEndpoint) rethrow;
      return automatic();
    }
  }

  static String pathOf(String id) => '$_path/${Uri.encodeComponent(id)}';

  static String _automaticPathOf(String id) => '$_automaticPath/${Uri.encodeComponent(id)}';

  static AutomaticImport _parse(Object? body) {
    final data = body is Map ? body['data'] : null;
    if (data is! Map<String, dynamic>) throw const ForkApiException(200);
    return AutomaticImport.fromJson(data);
  }
}
