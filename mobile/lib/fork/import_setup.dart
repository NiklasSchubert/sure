import 'package:http/http.dart' as http;

import 'api/fork_api_client.dart';
import 'automatic_import.dart';
import 'paged_entries.dart';
import 'phone_files.dart';

/// What a CSV file can hold. All other kinds of import need the browser.
enum ImportKind {
  transactions('TransactionImport'),
  trades('TradeImport'),
  accounts('AccountImport'),
  categories('CategoryImport'),
  merchants('MerchantImport'),
  rules('RuleImport'),
  mint('MintImport'),
  actual('ActualImport'),
  ynab('YnabImport');

  final String type;

  const ImportKind(this.type);

  static ImportKind? of(String? type) => values.where((kind) => kind.type == type).firstOrNull;
}

class FileColumn {
  final String name;
  final List<String> samples;

  /// Those that can read [samples].
  final Set<String> dateFormats;

  /// Null when there are too many to choose from.
  final List<String>? distinctValues;

  const FileColumn({
    required this.name,
    required this.samples,
    this.dateFormats = const {},
    this.distinctValues,
  });

  factory FileColumn.fromJson(Map<String, dynamic> json) => FileColumn(
        name: json['name'].toString(),
        samples: _strings(json['samples']),
        dateFormats: _strings(json['date_formats']).toSet(),
        distinctValues: json['distinct_values'] == null ? null : _strings(json['distinct_values']),
      );
}

typedef ImportField = ({String name, bool isRequired});
typedef ImportDateFormat = ({String format, String label});
typedef ImportRowField = ({String name, bool isEditable});
typedef ImportMappingStep = ({String name, int valuesCount, int openValuesCount});

/// The choices of an import by the server's names. Null for none.
typedef ImportChoices = Map<String, String?>;

class ImportSetup {
  final String id;
  final ImportKind kind;
  final String separator;
  final int skippedLines;
  final int fileRowsCount;
  final int maxRowsCount;
  final List<FileColumn> columns;
  final List<ImportField> fields;

  /// Further choices this kind has.
  final Set<String> formats;
  final List<ImportDateFormat> dateFormats;
  final List<String> numberFormats;
  final ImportChoices choices;

  /// Of the earlier import whose choices can be taken over.
  final DateTime? templateDate;
  final List<ImportRowField> rowFields;

  /// 0 before the rows were read with the choices.
  final int rowsCount;
  final int invalidRowsCount;
  final List<ImportMappingStep> mappingSteps;

  const ImportSetup({
    required this.id,
    required this.kind,
    required this.separator,
    required this.skippedLines,
    required this.fileRowsCount,
    required this.maxRowsCount,
    required this.columns,
    required this.fields,
    required this.formats,
    required this.dateFormats,
    required this.numberFormats,
    required this.choices,
    required this.templateDate,
    required this.rowFields,
    required this.rowsCount,
    required this.invalidRowsCount,
    required this.mappingSteps,
  });

  /// @throws [ForkApiException] for a kind this version does not know
  factory ImportSetup.fromJson(Map<String, dynamic> json) {
    final kind = ImportKind.of(json['type']?.toString());
    final file = json['file'];
    final choices = json['configuration'];
    final template = json['template'];
    if (kind == null || file is! Map) throw const ForkApiException(200);
    return ImportSetup(
      id: json['id'].toString(),
      kind: kind,
      separator: file['col_sep'].toString(),
      skippedLines: file['rows_to_skip'] as int,
      fileRowsCount: file['rows_count'] as int,
      maxRowsCount: file['max_rows_count'] as int,
      columns: _maps(file['columns']).map(FileColumn.fromJson).toList(),
      fields: [
        for (final field in _maps(json['columns']))
          (name: field['name'].toString(), isRequired: field['required'] == true),
      ],
      formats: _strings(json['formats']).toSet(),
      dateFormats: [
        for (final format in _maps(json['date_formats']))
          (format: format['format'].toString(), label: format['label'].toString()),
      ],
      numberFormats: _strings(json['number_formats']),
      choices: {
        if (choices is Map)
          for (final MapEntry(:key, :value) in choices.entries)
            if (key != 'rows_to_skip') key.toString(): value?.toString(),
      },
      templateDate:
          template is Map ? DateTime.tryParse(template['created_at'].toString())?.toLocal() : null,
      rowFields: [
        for (final field in _maps(json['row_fields']))
          (name: field['name'].toString(), isEditable: field['editable'] == true),
      ],
      rowsCount: json['rows_count'] as int,
      invalidRowsCount: json['invalid_rows_count'] as int,
      mappingSteps: [
        for (final step in _maps(json['mapping_steps']))
          (
            name: step['name'].toString(),
            valuesCount: step['values_count'] as int,
            openValuesCount: step['open_values_count'] as int,
          ),
      ],
    );
  }

  FileColumn? columnNamed(String? name) =>
      columns.where((column) => column.name == name).firstOrNull;
}

class ImportRow {
  final String id;
  final int number;
  final Map<String, String> values;
  final List<String> invalidFields;

  /// Whether the file has more values in this row than columns.
  final bool hasExtraValues;

  const ImportRow({
    required this.id,
    required this.number,
    required this.values,
    this.invalidFields = const [],
    this.hasExtraValues = false,
  });

  factory ImportRow.fromJson(Map<String, dynamic> json) {
    final values = json['values'];
    return ImportRow(
      id: json['id'].toString(),
      number: json['row_number'] as int,
      values: {
        if (values is Map)
          for (final MapEntry(:key, :value) in values.entries) key.toString(): value.toString(),
      },
      invalidFields: _strings(json['invalid_fields']),
      hasExtraValues: json['extra_values'] == true,
    );
  }

  bool get isValid => invalidFields.isEmpty;
}

typedef MappingTarget = ({String id, String name});

/// What a value can become. [parentName] is that of a subcategory.
typedef MappingOption = ({String id, String name, String? parentName});
typedef MappingChoices = ({bool createsRecords, List<MappingOption> options});

/// What becomes of a value of the file.
class ImportMapping {
  final String id;

  /// Empty for the rows without one.
  final String value;
  final int rowsCount;

  /// Whether the import creates a record of this name.
  final bool isCreated;
  final MappingTarget? target;

  /// Whether it keeps the import from being published.
  final bool isOpen;

  const ImportMapping({
    required this.id,
    required this.value,
    required this.rowsCount,
    required this.isCreated,
    required this.target,
    required this.isOpen,
  });

  factory ImportMapping.fromJson(Map<String, dynamic> json) {
    final target = json['target'];
    return ImportMapping(
      id: json['id'].toString(),
      value: json['value'].toString(),
      rowsCount: json['rows_count'] as int,
      isCreated: json['create'] == true,
      target: target is Map ? (id: target['id'].toString(), name: target['name'].toString()) : null,
      isOpen: json['open'] == true,
    );
  }
}

/// Every method throws [ForkApiException].
class ImportSetupService {
  static const _path = '/api/v1/import_setups';

  final ForkApiClient _api;

  ImportSetupService({http.Client? client}) : _api = ForkApiClient(client: client);

  /// Those the user may import.
  Future<Set<ImportKind>> fetchKinds({required String accessToken}) async {
    final body = await _api.get(_path, accessToken: accessToken);
    return {
      for (final kind in _maps(body is Map ? body['data'] : null))
        if (kind['allowed'] == true)
          if (ImportKind.of(kind['type']?.toString()) case final known?) known,
    };
  }

  /// Imports nothing yet.
  ///
  /// @throws [TransferCancelledException]
  Future<ImportSetup> upload({
    required String accessToken,
    required PickedFile picked,
    required ImportKind kind,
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
        fields: {'type': kind.type, if (accountId != null) 'account_id': accountId},
        onProgress: onProgress,
        cancellation: cancellation,
      ));

  Future<ImportSetup> fetch({required String accessToken, required String id}) async =>
      _parse(await _api.get(_pathOf(id), accessToken: accessToken));

  /// Reads the columns of the file in another way.
  Future<ImportSetup> readFile({
    required String accessToken,
    required String id,
    required String separator,
    required int skippedLines,
  }) async =>
      _parse(await _api.patch(
        '${_pathOf(id)}/file',
        accessToken: accessToken,
        body: {'col_sep': separator, 'rows_to_skip': skippedLines},
      ));

  Future<ImportSetup> takeTemplate({required String accessToken, required String id}) async =>
      _parse(await _api.post('${_pathOf(id)}/template', accessToken: accessToken));

  /// Reads the rows of the file. Those read before are gone, with all corrections.
  Future<ImportSetup> readRows({
    required String accessToken,
    required String id,
    required ImportChoices choices,
  }) async =>
      _parse(await _api.patch(
        _pathOf(id),
        accessToken: accessToken,
        body: {for (final MapEntry(:key, :value) in choices.entries) key: value ?? ''},
      ));

  Future<EntryPage<ImportRow, void>> fetchRows({
    required String accessToken,
    required String id,
    required int page,
    required bool onlyInvalid,
  }) async {
    final body = await _fetchPage(accessToken, '${_pathOf(id)}/rows', page, {
      if (onlyInvalid) 'invalid': 'true',
    });
    return (
      entries: _maps(body['data']).map(ImportRow.fromJson).toList(),
      totalPages: _totalPages(body),
      overview: null,
    );
  }

  Future<ImportRow> changeRow({
    required String accessToken,
    required String id,
    required String rowId,
    required Map<String, String> values,
  }) async =>
      ImportRow.fromJson(_data(
        await _api.patch(_rowPath(id, rowId), accessToken: accessToken, body: values),
      ));

  /// Until the rows are read again.
  Future<void> leaveRowOut({
    required String accessToken,
    required String id,
    required String rowId,
  }) =>
      _api.delete(_rowPath(id, rowId), accessToken: accessToken);

  Future<EntryPage<ImportMapping, MappingChoices>> fetchMappings({
    required String accessToken,
    required String id,
    required String step,
    required int page,
  }) async {
    final body = await _fetchPage(accessToken, '${_pathOf(id)}/mappings', page, {'step': step});
    final meta = body['meta'];
    return (
      entries: _maps(body['data']).map(ImportMapping.fromJson).toList(),
      totalPages: _totalPages(body),
      overview: (
        createsRecords: meta is Map && meta['creates_records'] == true,
        options: [
          for (final option in _maps(meta is Map ? meta['options'] : null))
            (
              id: option['id'].toString(),
              name: option['name'].toString(),
              parentName: option['parent_name']?.toString(),
            ),
        ],
      ),
    );
  }

  /// Without [targetId] and [creates] the value goes nowhere.
  Future<ImportMapping> choose({
    required String accessToken,
    required String id,
    required String mappingId,
    String? targetId,
    bool creates = false,
  }) async =>
      ImportMapping.fromJson(_data(await _api.patch(
        '${_pathOf(id)}/mappings/${Uri.encodeComponent(mappingId)}',
        accessToken: accessToken,
        body: {'target_id': targetId, 'create': creates},
      )));

  Future<Map<String, dynamic>> _fetchPage(
    String accessToken,
    String path,
    int page,
    Map<String, String> query,
  ) async {
    final body = await _api.get(
      path,
      accessToken: accessToken,
      query: {...query, 'page': '$page', 'per_page': '$_rowsPerPage'},
    );
    if (body is! Map<String, dynamic>) throw const ForkApiException(200);
    return body;
  }

  static const _rowsPerPage = 50;

  static int _totalPages(Map<String, dynamic> body) {
    final meta = body['meta'];
    final totalPages = meta is Map ? meta['total_pages'] : null;
    return totalPages is int ? totalPages : 1;
  }

  static String _pathOf(String id) => '${AutomaticImportService.pathOf(id)}/setup';

  static String _rowPath(String id, String rowId) =>
      '${_pathOf(id)}/rows/${Uri.encodeComponent(rowId)}';

  static ImportSetup _parse(Object? body) => ImportSetup.fromJson(_data(body));

  static Map<String, dynamic> _data(Object? body) {
    final data = body is Map ? body['data'] : null;
    if (data is! Map<String, dynamic>) throw const ForkApiException(200);
    return data;
  }
}

Iterable<Map<String, dynamic>> _maps(Object? list) =>
    list is List ? list.whereType<Map<String, dynamic>>() : const [];

List<String> _strings(Object? list) =>
    list is List ? [for (final entry in list) entry.toString()] : const [];
