import 'import_setup.dart';

/// The names of the choices that are no column of a field.
abstract final class ImportChoice {
  static const dateFormat = 'date_format';
  static const numberFormat = 'number_format';
  static const signs = 'signage_convention';
  static const signSource = 'amount_type_strategy';
  static const typeColumn = 'entity_type_col_label';
  static const typeValue = 'amount_type_identifier_value';
  static const typeMeaning = 'amount_type_inflow_value';

  static const incomePositive = 'inflows_positive';
  static const incomeNegative = 'inflows_negative';
  static const bySign = 'signed_amount';
  static const byColumn = 'custom_column';

  static String columnOf(String field) => '${field}_col_label';
}

/// One page of setting up an import.
sealed class SetupStep {
  const SetupStep();
}

class TemplateStep extends SetupStep {
  final DateTime date;

  const TemplateStep(this.date);
}

class FileStep extends SetupStep {
  const FileStep();
}

class ColumnStep extends SetupStep {
  final ImportField field;

  const ColumnStep(this.field);
}

class DateFormatStep extends SetupStep {
  const DateFormatStep();
}

/// [amountField] is the field with the numbers to show.
class NumberFormatStep extends SetupStep {
  final String amountField;

  const NumberFormatStep(this.amountField);
}

/// How income is told from expenses, or buys from sells.
class SignStep extends SetupStep {
  final String amountField;
  final bool canUseColumn;

  const SignStep(this.amountField, {required this.canUseColumn});
}

class TypeColumnStep extends SetupStep {
  const TypeColumnStep();
}

class TypeValueStep extends SetupStep {
  const TypeValueStep();
}

class TypeMeaningStep extends SetupStep {
  const TypeMeaningStep();
}

class RowsStep extends SetupStep {
  const RowsStep();
}

class MappingStep extends SetupStep {
  final String name;

  const MappingStep(this.name);
}

/// What there is to ask with these [choices], in the order of the pages.
List<SetupStep> questionsFor(ImportSetup setup, ImportChoices choices) {
  final templateDate = setup.templateDate;
  final isFirstTime = setup.rowsCount == 0;
  return [
    if (templateDate != null && isFirstTime) TemplateStep(templateDate),
    const FileStep(),
    for (final field in setup.fields) ...[
      ColumnStep(field),
      ..._formatQuestions(setup, choices, field.name),
    ],
  ];
}

List<SetupStep> _formatQuestions(ImportSetup setup, ImportChoices choices, String field) {
  if (field == 'date') return [if (_asksDateFormat(setup, choices)) const DateFormatStep()];

  final isAmount = field == 'amount' || field == 'qty';
  if (!isAmount) return const [];

  final canUseColumn = setup.formats.contains(ImportChoice.signSource);
  final usesColumn = canUseColumn && choices[ImportChoice.signSource] == ImportChoice.byColumn;
  return [
    if (setup.formats.contains(ImportChoice.numberFormat)) NumberFormatStep(field),
    if (setup.formats.contains(ImportChoice.signs)) SignStep(field, canUseColumn: canUseColumn),
    if (usesColumn) ...const [TypeColumnStep(), TypeValueStep(), TypeMeaningStep()],
  ];
}

/// Not when there is no date, or only one way to read it.
bool _asksDateFormat(ImportSetup setup, ImportChoices choices) {
  final column = setup.columnNamed(choices[ImportChoice.columnOf('date')]);
  return column != null && column.dateFormats.length != 1;
}

/// The pages after the rows of the file were read.
List<SetupStep> reviewStepsFor(ImportSetup setup) => [
      if (setup.rowsCount > 0) ...[
        const RowsStep(),
        for (final step in setup.mappingSteps)
          if (step.valuesCount > 0) MappingStep(step.name),
      ],
    ];

bool isAnswered(SetupStep step, ImportSetup setup, ImportChoices choices) => switch (step) {
      ColumnStep(:final field) =>
        !field.isRequired || choices[ImportChoice.columnOf(field.name)] != null,
      DateFormatStep() => choices[ImportChoice.dateFormat] != null,
      NumberFormatStep() => choices[ImportChoice.numberFormat] != null,
      SignStep(:final canUseColumn) => _hasSigns(choices, canUseColumn: canUseColumn),
      TypeColumnStep() => choices[ImportChoice.typeColumn] != null,
      TypeValueStep() => choices[ImportChoice.typeValue] != null,
      TypeMeaningStep() => choices[ImportChoice.typeMeaning] != null,
      RowsStep() => setup.invalidRowsCount == 0,
      MappingStep(:final name) =>
        setup.mappingSteps.every((step) => step.name != name || step.openValuesCount == 0),
      TemplateStep() || FileStep() => true,
    };

bool _hasSigns(ImportChoices choices, {required bool canUseColumn}) {
  final hasSigns = choices[ImportChoice.signs] != null;
  if (!canUseColumn) return hasSigns;
  return switch (choices[ImportChoice.signSource]) {
    ImportChoice.byColumn => true,
    ImportChoice.bySign => hasSigns,
    _ => false,
  };
}

/// What the import starts with: its choices so far, and columns that are called
/// like the field they are for.
ImportChoices initialChoices(ImportSetup setup, Iterable<String> Function(String field) namesOf) {
  String? columnNamedLike(String field) {
    final names = {field, ...namesOf(field)}.map((name) => name.toLowerCase());
    return setup.columns
        .where((column) => names.contains(column.name.trim().toLowerCase()))
        .firstOrNull
        ?.name;
  }

  final isFirstTime = setup.rowsCount == 0;
  final choices = {
    for (final MapEntry(:key, :value) in setup.choices.entries)
      key: _isColumnChoice(key) ? setup.columnNamed(value)?.name : value,
  };
  final guessed = {
    for (final field in setup.fields)
      if (isFirstTime && choices[ImportChoice.columnOf(field.name)] == null)
        ImportChoice.columnOf(field.name): columnNamedLike(field.name),
  };
  return _withFittingDateFormat(setup, {...choices, ...guessed});
}

/// [choices] after the user answered with [answers]. Forgets what no longer fits.
ImportChoices withAnswers(ImportSetup setup, ImportChoices choices, ImportChoices answers) {
  final changesTypeColumn = answers.containsKey(ImportChoice.typeColumn) &&
      answers[ImportChoice.typeColumn] != choices[ImportChoice.typeColumn];
  return _withFittingDateFormat(setup, {
    ...choices,
    if (changesTypeColumn) ...{ImportChoice.typeValue: null, ImportChoice.typeMeaning: null},
    ...answers,
  });
}

bool _isColumnChoice(String name) => name.endsWith('_col_label');

ImportChoices _withFittingDateFormat(ImportSetup setup, ImportChoices choices) {
  if (!setup.formats.contains(ImportChoice.dateFormat)) return choices;
  final column = setup.columnNamed(choices[ImportChoice.columnOf('date')]);
  final fitting = column?.dateFormats ?? const <String>{};
  if (fitting.isEmpty || fitting.contains(choices[ImportChoice.dateFormat])) return choices;
  return {...choices, ImportChoice.dateFormat: fitting.length == 1 ? fitting.single : null};
}
