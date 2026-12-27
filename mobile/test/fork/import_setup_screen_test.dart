import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sure_mobile/fork/import_setup.dart';
import 'package:sure_mobile/fork/import_setup_screen.dart';

import 'support/account_entries_harness.dart';
import 'support/import_setup_fixtures.dart';

const _path = '/api/v1/imports/imp/setup';

Map<String, dynamic> _rowJson(
  int number, {
  Map<String, String> values = const {'date': '15.05.2024', 'amount': '45.12', 'name': 'Shop'},
  List<String> invalidFields = const [],
}) =>
    {
      'id': 'row$number',
      'row_number': number,
      'values': values,
      'invalid_fields': invalidFields,
    };

Map<String, dynamic> _mappingJson(
  String value, {
  bool isCreated = true,
  bool isOpen = false,
  Map<String, String>? target,
}) =>
    {
      'id': 'map-$value',
      'value': value,
      'rows_count': 2,
      'create': isCreated,
      'open': isOpen,
      'target': target,
    };

void main() {
  late Map<String, dynamic> setup;
  late Map<String, dynamic> setupWithRows;
  late List<Map<String, dynamic>> rows;
  late List<Map<String, dynamic>> mappings;
  late bool createsRecords;
  late AccountServer server;
  late bool? answer;
  http.Response? Function(http.Request request)? refuse;

  setUp(() {
    setup = setupJson();
    setupWithRows = setupJson(rowsCount: 3);
    rows = [for (var number = 1; number <= 3; number++) _rowJson(number)];
    mappings = [];
    createsRecords = true;
    answer = null;
    refuse = null;
    server = AccountServer((request) {
      final refusal = refuse?.call(request);
      if (refusal != null) return refusal;
      final path = request.url.path;
      if (path == '$_path/rows') return jsonResponse({'data': rows, 'meta': {'total_pages': 1}});
      if (path == '$_path/mappings') {
        return jsonResponse({
          'data': mappings,
          'meta': {
            'total_pages': 1,
            'creates_records': createsRecords,
            'options': [
              {'id': 'food', 'name': 'Food', 'parent_name': null},
              {'id': 'bakery', 'name': 'Bakery', 'parent_name': 'Food'},
            ],
          },
        });
      }
      if (request.method == 'PATCH' && path == _path) setup = setupWithRows;
      return jsonResponse({'data': setup});
    });
  });

  Future<void> pump(WidgetTester tester, {bool hideAmounts = false}) async {
    await server.pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            answer = await Navigator.of(context).push(
              MaterialPageRoute<bool>(
                builder: (_) => ImportSetupScreen(
                  id: 'imp',
                  service: ImportSetupService(client: server.client),
                ),
              ),
            );
          },
          child: const Text('Start'),
        ),
      ),
      hideAmounts: hideAmounts,
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  bool canGoOn(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Next')).onPressed != null;

  Map<String, dynamic> sentBody(http.Request request) =>
      jsonDecode(request.body) as Map<String, dynamic>;

  Future<void> answerQuestions(WidgetTester tester) async {
    await tap(tester, 'Next');
    await tap(tester, 'Buchungstag');
    await tap(tester, 'Next');
    await tap(tester, 'Betrag');
    await tap(tester, 'Next');
    await tap(tester, '1.234,56');
    await tap(tester, 'Next');
  }

  group('the questions', () {
    testWidgets('come one by one and show values of the file', (tester) async {
      await pump(tester);
      expect(find.text('Are these the columns of your file?'), findsOneWidget);
      expect(find.text('15.05.2024 · 17.05.2024'), findsOneWidget);
      await tap(tester, 'Next');

      expect(find.text('Which column holds this: Date?'), findsOneWidget);
      expect(find.text('45,12 · 1500,00'), findsOneWidget);
      expect(canGoOn(tester), isFalse);
      await tap(tester, 'Buchungstag');
      expect(canGoOn(tester), isTrue);
    });

    testWidgets('send every choice once all are answered', (tester) async {
      await pump(tester);
      await answerQuestions(tester);
      expect(find.textContaining('In the file: 45,12'), findsOneWidget);
      await tap(tester, 'Income is positive, expenses negative');
      expect(server.sent('PATCH'), isEmpty);
      await tap(tester, 'Next');

      expect(sentBody(server.sent('PATCH').single), {
        'date_col_label': 'Buchungstag',
        'amount_col_label': 'Betrag',
        'date_format': '%d.%m.%Y',
        'number_format': '1.234,56',
        'amount_type_strategy': 'signed_amount',
        'signage_convention': 'inflows_positive',
      });
      expect(find.text('Check the rows'), findsOneWidget);
    });

    testWidgets('ask what a type column means', (tester) async {
      await pump(tester);
      await answerQuestions(tester);
      await tap(tester, 'Another column tells them apart');
      await tap(tester, 'Next');
      // Only it has few enough values
      expect(find.byType(RadioListTile<String?>), findsOneWidget);
      await tap(tester, 'Art');
      await tap(tester, 'Next');
      await tap(tester, 'H');
      await tap(tester, 'Next');
      expect(find.text('What does "H" stand for?'), findsOneWidget);
      await tap(tester, 'Income');
      await tap(tester, 'Next');

      final body = sentBody(server.sent('PATCH').single);
      expect(body['amount_type_strategy'], 'custom_column');
      expect(body['entity_type_col_label'], 'Art');
      expect(body['amount_type_identifier_value'], 'H');
      expect(body['amount_type_inflow_value'], 'inflows_positive');
    });

    testWidgets('let one go back without losing answers', (tester) async {
      await pump(tester);
      await tap(tester, 'Next');
      await tap(tester, 'Buchungstag');
      await tap(tester, 'Next');
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Which column holds this: Date?'), findsOneWidget);
      expect(canGoOn(tester), isTrue);
    });

    testWidgets('read the file with another separator', (tester) async {
      await pump(tester);
      setup = setupJson(
        separator: ';',
        fileColumns: [columnJson('Other', ['1'])],
      );
      await tap(tester, 'Semicolon ( ; )');

      final request = server.sent('PATCH').single;
      expect(request.url.path, '$_path/file');
      expect(sentBody(request), {'col_sep': ';', 'rows_to_skip': 0});
      expect(find.text('Other'), findsOneWidget);
      expect(find.text('Buchungstag'), findsNothing);
    });

    testWidgets('skip lines above the header', (tester) async {
      await pump(tester);
      await tester.ensureVisible(find.byTooltip('One line more'));
      await tester.tap(find.byTooltip('One line more'));
      await tester.pumpAndSettle();

      expect(sentBody(server.sent('PATCH').single), {'col_sep': ',', 'rows_to_skip': 1});
    });

    testWidgets('are skipped when the last settings fit', (tester) async {
      setup = setupJson(templateDate: '2026-05-04T12:00:00Z');
      await pump(tester);
      expect(find.text('Use the settings of your last import?'), findsOneWidget);
      setup = setupJson(
        templateDate: '2026-05-04T12:00:00Z',
        configuration: {
          'date_col_label': 'Buchungstag',
          'amount_col_label': 'Betrag',
          'date_format': '%d.%m.%Y',
          'number_format': '1.234,56',
          'amount_type_strategy': 'signed_amount',
          'signage_convention': 'inflows_positive',
        },
      );
      await tap(tester, 'Use them');

      expect(server.sent('POST').single.url.path, '$_path/template');
      expect(server.sent('PATCH').single.url.path, _path);
      expect(find.text('Check the rows'), findsOneWidget);
    });

    testWidgets('remain when the last settings do not fit this file', (tester) async {
      setup = setupJson(templateDate: '2026-05-04T12:00:00Z');
      await pump(tester);
      setup = setupJson(
        templateDate: '2026-05-04T12:00:00Z',
        configuration: {'date_col_label': 'Gone', 'amount_col_label': 'Betrag'},
      );
      await tap(tester, 'Use them');

      expect(server.sent('PATCH'), isEmpty);
      expect(find.text('Are these the columns of your file?'), findsOneWidget);
    });

    testWidgets('do not read a file with too many rows', (tester) async {
      setup = setupJson(type: 'MerchantImport', fields: [], formats: [], fileRowsCount: 10001);
      await pump(tester);
      await tap(tester, 'Next');

      expect(find.textContaining('more than 10000 rows'), findsOneWidget);
      expect(server.sent('PATCH'), isEmpty);
    });

    testWidgets('warn before corrected rows are read again', (tester) async {
      setup = setupJson(type: 'AccountImport', fields: [fieldJson('name')], formats: [], rowsCount: 3);
      await pump(tester);
      expect(find.text('Check the rows'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, 'Next');
      // Nothing changed, so nothing is read
      expect(find.text('Check the rows'), findsOneWidget);
      expect(server.sent('PATCH'), isEmpty);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, 'Betrag');
      await tap(tester, 'Next');
      expect(find.text('Read the rows again?'), findsOneWidget);
      await tap(tester, 'Cancel');
      expect(server.sent('PATCH'), isEmpty);
      await tap(tester, 'Next');
      await tap(tester, 'Read again');
      expect(server.sent('PATCH'), hasLength(1));
    });

    testWidgets('stay when the server refuses the choices', (tester) async {
      setup = setupJson(type: 'MerchantImport', fields: [], formats: []);
      await pump(tester);
      refuse = (request) => request.method == 'PATCH'
          ? jsonResponse({'error': 'validation_failed', 'message': 'Refused'}, 422)
          : null;
      await tap(tester, 'Next');

      expect(find.textContaining('Check the columns and formats'), findsOneWidget);
      expect(canGoOn(tester), isTrue);
    });

    testWidgets('name the column a file without choices needs', (tester) async {
      setup = setupJson(type: 'CategoryImport', fields: [], formats: []);
      await pump(tester);
      expect(
        find.textContaining('a column called "name". It can also have these: color'),
        findsOneWidget,
      );
      for (final (code, text) in [
        ('missing_columns', 'The file has no column called "name"'),
        ('duplicate_columns', 'Several columns have the same name'),
      ]) {
        refuse = (request) => request.method == 'PATCH'
            ? jsonResponse({'error': code, 'message': 'x'}, 422)
            : null;
        await tap(tester, 'Next');
        expect(find.textContaining(text), findsOneWidget);
        ScaffoldMessenger.of(tester.element(find.text('Next'))).clearSnackBars();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('hide amounts except where the way they are written matters', (tester) async {
      setup = setupJson(
        fileColumns: [
          columnJson('Buchungstag', ['15.05.2024'], dateFormats: ['%d.%m.%Y']),
          columnJson('Betrag', ['-1.234,56 €', '20']),
          columnJson('Art', ['Shop 24 Berlin']),
        ],
      );
      await pump(tester, hideAmounts: true);
      expect(find.text('-•••• € · ••••'), findsOneWidget);
      expect(find.text('15.05.2024'), findsOneWidget);
      expect(find.text('Shop 24 Berlin'), findsOneWidget);
      await tap(tester, 'Next');
      expect(find.text('-•••• € · ••••'), findsOneWidget);
      await tap(tester, 'Buchungstag');
      await tap(tester, 'Next');
      await tap(tester, 'Betrag');
      await tap(tester, 'Next');
      expect(find.textContaining('-1.234,56 €'), findsOneWidget);
      await tap(tester, '1.234,56');
      await tap(tester, 'Next');
      expect(find.text('How does the file show income and expenses?'), findsOneWidget);
      expect(find.textContaining('-1.234,56 €'), findsOneWidget);
    });

    testWidgets('explain a server that cannot ask them', (tester) async {
      refuse = (_) => http.Response('<html></html>', 404);
      await pump(tester);
      expect(find.textContaining('Your server cannot do this from the app yet'), findsOneWidget);
    });
  });

  group('the rows', () {
    setUp(() {
      setup = setupJson(
        rowsCount: 2,
        invalidRowsCount: 1,
        configuration: {'date_format': '%d.%m.%Y'},
      );
      rows = [
        _rowJson(
          2,
          values: {'date': 'gestern', 'amount': '45.12', 'name': 'Shop'},
          invalidFields: ['date'],
        ),
      ];
    });

    testWidgets('with problems come first and hold up the import', (tester) async {
      await pump(tester);

      final request = server.requests.singleWhere((r) => r.url.path == '$_path/rows');
      expect(request.url.queryParameters['invalid'], 'true');
      expect(find.text('gestern · 45,12 · Shop'), findsOneWidget);
      expect(find.text('Row 2 · Check: Date'), findsOneWidget);
      expect(canGoOn(tester), isFalse);

      await tap(tester, 'All rows (2)');
      expect(server.requests.last.url.queryParameters.containsKey('invalid'), isFalse);
    });

    testWidgets('with more values than columns say so', (tester) async {
      rows = [
        {..._rowJson(2, invalidFields: ['date', 'amount']), 'extra_values': true},
      ];
      await pump(tester);
      expect(find.text('Row 2 · More values than columns'), findsOneWidget);
      await tester.tap(find.text('Row 2 · More values than columns'));
      await tester.pumpAndSettle();
      expect(find.textContaining('some may be in the wrong place'), findsOneWidget);
    });

    testWidgets('can be corrected', (tester) async {
      await pump(tester);
      await tap(tester, 'gestern · 45,12 · Shop');
      expect(find.text('A day in the past, written like DD.MM.YYYY'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'gestern'), '16.05.2024');
      await tester.enterText(find.widgetWithText(TextField, '45,12'), '46,51');

      refuse = (request) {
        if (request.method != 'PATCH') return null;
        setup = setupJson(rowsCount: 2);
        rows = [];
        return jsonResponse({'data': _rowJson(2)});
      };
      await tap(tester, 'Save');

      final request = server.sent('PATCH').single;
      expect(request.url.path, '$_path/rows/row2');
      expect(sentBody(request), {'date': '16.05.2024', 'amount': '46.51'});
      expect(find.text('No row has a problem'), findsOneWidget);
      expect(canGoOn(tester), isTrue);
    });

    testWidgets('stay open while a problem remains', (tester) async {
      await pump(tester);
      await tap(tester, 'gestern · 45,12 · Shop');
      await tester.enterText(find.widgetWithText(TextField, 'gestern'), 'heute');
      refuse = (request) => request.method == 'PATCH'
          ? jsonResponse({
              'data': _rowJson(2, values: {'date': 'heute'}, invalidFields: ['date']),
            })
          : null;
      await tap(tester, 'Save');

      expect(find.text('The row still has a problem'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'heute'), findsOneWidget);
    });

    testWidgets('do not take an amount that is no number', (tester) async {
      await pump(tester);
      await tap(tester, 'gestern · 45,12 · Shop');
      await tester.enterText(find.widgetWithText(TextField, '45,12'), 'viel');
      await tap(tester, 'Save');

      expect(find.text('Enter a number'), findsOneWidget);
      expect(server.sent('PATCH'), isEmpty);
    });

    testWidgets('can be left out after asking', (tester) async {
      await pump(tester);
      await tap(tester, 'gestern · 45,12 · Shop');
      await tap(tester, 'Leave row out');
      expect(server.sent('DELETE'), isEmpty);
      refuse = (request) {
        if (request.method != 'DELETE') return null;
        setup = setupJson(rowsCount: 1);
        rows = [];
        return http.Response('', 204);
      };
      await tap(tester, 'Leave row out');

      expect(server.sent('DELETE').single.url.path, '$_path/rows/row2');
      expect(find.text('No row has a problem'), findsOneWidget);
      expect(canGoOn(tester), isTrue);
    });

    testWidgets('hide their amounts', (tester) async {
      await pump(tester, hideAmounts: true);
      expect(find.textContaining('45,12'), findsNothing);
      expect(find.textContaining('••••'), findsOneWidget);
    });

    testWidgets('complete the setup when nothing is left to assign', (tester) async {
      setup = setupJson(rowsCount: 3);
      await pump(tester);
      await tap(tester, 'Next');

      expect(find.text('Start'), findsOneWidget);
      expect(answer, isTrue);
    });
  });

  group('the values', () {
    setUp(() {
      setup = setupJson(rowsCount: 3, mappingSteps: [stepJson('categories')]);
      mappings = [_mappingJson('Essen')];
    });

    Future<void> open(WidgetTester tester) async {
      await pump(tester);
      await tap(tester, 'Next');
    }

    testWidgets('go to what exists', (tester) async {
      await open(tester);
      expect(find.text('Which categories do they become?'), findsOneWidget);
      expect(find.text('→ Create new'), findsOneWidget);
      await tap(tester, 'Essen');
      refuse = (request) => request.method == 'PATCH'
          ? jsonResponse({
              'data': _mappingJson(
                'Essen',
                isCreated: false,
                target: {'id': 'bakery', 'name': 'Bakery'},
              ),
            })
          : null;
      await tap(tester, 'Bakery');

      final request = server.sent('PATCH').single;
      expect(request.url.path, '$_path/mappings/map-Essen');
      expect(sentBody(request), {'target_id': 'bakery', 'create': false});
      expect(find.text('→ Bakery'), findsOneWidget);
    });

    testWidgets('can stay empty', (tester) async {
      await open(tester);
      await tap(tester, 'Essen');
      refuse = (request) => request.method == 'PATCH'
          ? jsonResponse({'data': _mappingJson('Essen', isCreated: false)})
          : null;
      await tap(tester, 'Leave empty');

      expect(sentBody(server.sent('PATCH').single), {'target_id': null, 'create': false});
      expect(find.text('→ Stays empty'), findsOneWidget);
    });

    testWidgets('cannot be created by guests', (tester) async {
      createsRecords = false;
      mappings = [_mappingJson('Essen', isOpen: true)];
      setup = setupJson(
        rowsCount: 3,
        mappingSteps: [stepJson('categories', openValuesCount: 1)],
      );
      await open(tester);
      expect(find.text('1 value still needs a choice.'), findsOneWidget);
      expect(canGoOn(tester), isFalse);
      await tap(tester, 'Essen');

      expect(find.text('Create new'), findsNothing);
      expect(find.textContaining('Guests cannot create any'), findsOneWidget);
    });

    testWidgets('need an account and cannot leave it empty', (tester) async {
      setup = setupJson(rowsCount: 3, mappingSteps: [stepJson('accounts', openValuesCount: 1)]);
      mappings = [_mappingJson('', isCreated: false, isOpen: true)];
      await open(tester);
      expect(find.text('→ Choose'), findsOneWidget);
      await tap(tester, '2 rows without a value');

      expect(find.text('Leave empty'), findsNothing);
      expect(find.text('Create new'), findsNothing);
      expect(find.text('Food'), findsNWidgets(2));
    });

    testWidgets('name kinds of accounts', (tester) async {
      setup = setupJson(rowsCount: 3, mappingSteps: [stepJson('account_types')]);
      mappings = [
        _mappingJson('Giro', isCreated: false, target: {'id': 'Depository', 'name': 'Depository'}),
      ];
      await open(tester);
      expect(find.text('→ Bank account'), findsOneWidget);
    });

    testWidgets('are loaded again when a choice no longer exists', (tester) async {
      await open(tester);
      await tap(tester, 'Essen');
      refuse = (request) => request.method == 'PATCH'
          ? jsonResponse({'error': 'unknown_target', 'message': 'x'}, 422)
          : null;
      await tap(tester, 'Food');

      expect(find.textContaining('This choice no longer exists'), findsOneWidget);
      expect(server.requests.where((r) => r.url.path == '$_path/mappings'), hasLength(2));
    });

    testWidgets('complete the setup', (tester) async {
      await open(tester);
      await tap(tester, 'Next');
      expect(answer, isTrue);
    });
  });
}
