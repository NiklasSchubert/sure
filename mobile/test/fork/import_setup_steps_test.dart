import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/import_setup.dart';
import 'package:sure_mobile/fork/import_setup_steps.dart';
import 'package:sure_mobile/fork/strings/import_setup_strings.dart';

import 'support/import_setup_fixtures.dart';

const _chosenDate = {'date_col_label': 'Buchungstag'};
const _bySign = {'amount_type_strategy': 'signed_amount'};
const _byColumn = {'amount_type_strategy': 'custom_column'};

void main() {
  List<Type> questions(Map<String, dynamic> json, [ImportChoices choices = const {}]) => [
        for (final step in questionsFor(ImportSetup.fromJson(json), choices)) step.runtimeType,
      ];

  ImportChoices initial(Map<String, dynamic> json) {
    final setup = ImportSetup.fromJson(json);
    return initialChoices(setup, (field) => ImportSetupStrings.namesOf(setup.kind, field));
  }

  test('asks each column and how its values are written', () {
    expect(questions(setupJson(), {..._chosenDate, ..._bySign}), [
      FileStep,
      ColumnStep,
      ColumnStep,
      NumberFormatStep,
      SignStep,
    ]);
  });

  test('asks what the types mean only when a column holds them', () {
    expect(
      questions(setupJson(), {..._chosenDate, ..._byColumn}).skip(5),
      [TypeColumnStep, TypeValueStep, TypeMeaningStep],
    );
    expect(questions(setupJson(), {..._chosenDate, ..._bySign}).skip(5), isEmpty);
  });

  for (final (formats, isAsked) in [
    (['%d.%m.%Y'], false),
    (['%d/%m/%Y', '%m/%d/%Y'], true),
    (<String>[], true),
  ]) {
    test('asks for the date format when $formats fit: $isAsked', () {
      final json = setupJson(
        fileColumns: [
          columnJson('Buchungstag', ['x'], dateFormats: formats),
        ],
      );
      expect(questions(json, _chosenDate).contains(DateFormatStep), isAsked);
    });
  }

  test('asks no formats of a file without any', () {
    final json = setupJson(type: 'CategoryImport', fields: [], formats: []);
    expect(questions(json), [FileStep]);
  });

  test('offers the last settings only before the rows were read', () {
    const date = '2026-05-04T12:00:00Z';
    expect(questions(setupJson(templateDate: date)).first, TemplateStep);
    expect(questions(setupJson(templateDate: date, rowsCount: 3)).first, FileStep);
  });

  test('reviews the rows, then only what has values to assign', () {
    final setup = ImportSetup.fromJson(setupJson(
      rowsCount: 3,
      mappingSteps: [stepJson('categories', valuesCount: 2), stepJson('tags', valuesCount: 0)],
    ));
    final steps = reviewStepsFor(setup);

    expect(steps, hasLength(2));
    expect(steps.first, isA<RowsStep>());
    expect(steps.last, isA<MappingStep>().having((step) => step.name, 'name', 'categories'));
    expect(reviewStepsFor(ImportSetup.fromJson(setupJson())), isEmpty);
  });

  test('recognizes columns by their English and German names', () {
    final choices = initial(setupJson(
      fileColumns: [
        columnJson('Datum', ['15.05.2024'], dateFormats: ['%d.%m.%Y']),
        columnJson(' AMOUNT ', ['1']),
      ],
    ));

    expect(choices['date_col_label'], 'Datum');
    expect(choices['amount_col_label'], ' AMOUNT ');
    expect(choices['date_format'], '%d.%m.%Y');
  });

  test('does not guess what was left open on purpose', () {
    final choices = initial(setupJson(
      rowsCount: 3,
      fileColumns: [columnJson('Name', ['a'])],
      fields: [fieldJson('name')],
      configuration: {'name_col_label': null},
    ));
    expect(choices['name_col_label'], isNull);
  });

  test('forgets a chosen column that the file does not have', () {
    final choices = initial(setupJson(configuration: {'date_col_label': 'Date'}));
    expect(choices['date_col_label'], isNull);
  });

  test('a new column forgets the date format that cannot read it', () {
    final setup = ImportSetup.fromJson(setupJson(
      fileColumns: [
        columnJson('A', ['15.05.2024'], dateFormats: ['%d.%m.%Y']),
        columnJson('B', ['05/04/2024'], dateFormats: ['%d/%m/%Y', '%m/%d/%Y']),
      ],
    ));
    const before = {'date_col_label': 'A', 'date_format': '%d.%m.%Y'};

    expect(withAnswers(setup, before, {'date_col_label': 'B'})['date_format'], isNull);
    expect(withAnswers(setup, before, {'date_col_label': 'A'})['date_format'], '%d.%m.%Y');
  });

  test('a new type column forgets the meaning of the old values', () {
    final setup = ImportSetup.fromJson(setupJson());
    const before = {
      'entity_type_col_label': 'Art',
      'amount_type_identifier_value': 'H',
      'amount_type_inflow_value': 'inflows_positive',
    };

    final changed = withAnswers(setup, before, {'entity_type_col_label': 'Betrag'});
    expect(changed['amount_type_identifier_value'], isNull);
    expect(changed['amount_type_inflow_value'], isNull);
    expect(withAnswers(setup, before, {'entity_type_col_label': 'Art'}), before);
  });

  for (final (step, choices, expected) in <(SetupStep, ImportChoices, bool)>[
    (const ColumnStep((name: 'date', isRequired: true)), const {}, false),
    (const ColumnStep((name: 'date', isRequired: true)), _chosenDate, true),
    (const ColumnStep((name: 'tags', isRequired: false)), const {}, true),
    (const SignStep('amount', canUseColumn: true), const {'signage_convention': 'x'}, false),
    (const SignStep('amount', canUseColumn: true), _bySign, false),
    (
      const SignStep('amount', canUseColumn: true),
      const {..._bySign, 'signage_convention': 'x'},
      true,
    ),
    (const SignStep('amount', canUseColumn: true), _byColumn, true),
    (const SignStep('qty', canUseColumn: false), const {}, false),
    (const SignStep('qty', canUseColumn: false), const {'signage_convention': 'x'}, true),
  ]) {
    test('${step.runtimeType} with $choices is answered: $expected', () {
      expect(isAnswered(step, ImportSetup.fromJson(setupJson()), choices), expected);
    });
  }

  for (final openCount in [0, 1]) {
    test('$openCount open rows and values', () {
      final setup = ImportSetup.fromJson(setupJson(
        rowsCount: 3,
        invalidRowsCount: openCount,
        mappingSteps: [stepJson('accounts', openValuesCount: openCount)],
      ));
      expect(isAnswered(const RowsStep(), setup, const {}), openCount == 0);
      expect(isAnswered(const MappingStep('accounts'), setup, const {}), openCount == 0);
    });
  }
}
