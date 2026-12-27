/// As the server answers about the setup of the import `imp`.
Map<String, dynamic> setupJson({
  String type = 'TransactionImport',
  String separator = ',',
  int skippedLines = 0,
  int fileRowsCount = 3,
  List<Map<String, dynamic>>? fileColumns,
  List<Map<String, dynamic>>? fields,
  List<String> formats = const [
    'rows_to_skip',
    'date_format',
    'number_format',
    'amount_type_strategy',
    'signage_convention',
  ],
  Map<String, Object?> configuration = const {},
  String? templateDate,
  int rowsCount = 0,
  int invalidRowsCount = 0,
  List<Map<String, dynamic>> mappingSteps = const [],
}) =>
    {
      'id': 'imp',
      'type': type,
      'status': 'pending',
      'file': {
        'col_sep': separator,
        'rows_to_skip': skippedLines,
        'rows_count': fileRowsCount,
        'max_rows_count': 10000,
        'columns': fileColumns ??
            [
              columnJson('Buchungstag', ['15.05.2024', '17.05.2024'], dateFormats: ['%d.%m.%Y']),
              columnJson('Betrag', ['45,12', '1500,00']),
              columnJson('Art', ['S', 'H'], distinctValues: ['S', 'H']),
            ],
      },
      'columns': fields ?? [fieldJson('date', isRequired: true), fieldJson('amount', isRequired: true)],
      'formats': formats,
      'date_formats': [
        {'format': '%d.%m.%Y', 'label': 'DD.MM.YYYY'},
        {'format': '%m/%d/%Y', 'label': 'MM/DD/YYYY'},
        {'format': '%d/%m/%Y', 'label': 'DD/MM/YYYY'},
      ],
      'number_formats': ['1,234.56', '1.234,56'],
      'configuration': configuration,
      'template': templateDate == null ? null : {'created_at': templateDate},
      'row_fields': [
        {'name': 'date', 'editable': true},
        {'name': 'amount', 'editable': true},
        {'name': 'name', 'editable': true},
      ],
      'rows_count': rowsCount,
      'invalid_rows_count': invalidRowsCount,
      'mapping_steps': mappingSteps,
    };

Map<String, dynamic> columnJson(
  String name,
  List<String> samples, {
  List<String> dateFormats = const [],
  List<String>? distinctValues,
}) =>
    {
      'name': name,
      'samples': samples,
      'date_formats': dateFormats,
      'distinct_values': distinctValues,
    };

Map<String, dynamic> fieldJson(String name, {bool isRequired = false}) =>
    {'name': name, 'required': isRequired};

Map<String, dynamic> stepJson(String name, {int valuesCount = 1, int openValuesCount = 0}) =>
    {'name': name, 'values_count': valuesCount, 'open_values_count': openValuesCount};

Map<String, dynamic> kindsJson({Set<String> refused = const {}}) => {
      'data': [
        for (final type in const [
          'TransactionImport',
          'TradeImport',
          'AccountImport',
          'MintImport',
          'ActualImport',
          'YnabImport',
          'CategoryImport',
          'RuleImport',
          'MerchantImport',
        ])
          {'type': type, 'allowed': !refused.contains(type)},
      ],
    };
