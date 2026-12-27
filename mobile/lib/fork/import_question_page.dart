import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/privacy_provider.dart';
import '../theme/sure_spacing.dart';
import '../utils/money_masker.dart';
import 'device_locale.dart';
import 'import_setup.dart';
import 'import_setup_page.dart';
import 'import_setup_steps.dart';
import 'list_page_parts.dart';
import 'strings/import_setup_strings.dart';

typedef _Option = ({String? value, String title, String? subtitle});

/// Asks one [step] about the file of an import.
class ImportQuestionPage extends StatelessWidget {
  final SetupStep step;
  final ImportSetup setup;
  final ImportChoices choices;
  final SetupNavigation navigation;

  /// Why the file could not be imported without questions.
  final String? reason;
  final ValueChanged<ImportChoices> onAnswered;
  final VoidCallback onTemplateTaken;
  final void Function({required String separator, required int skippedLines}) onFileReadAgain;

  const ImportQuestionPage({
    super.key,
    required this.step,
    required this.setup,
    required this.choices,
    required this.navigation,
    this.reason,
    required this.onAnswered,
    required this.onTemplateTaken,
    required this.onFileReadAgain,
  });

  @override
  Widget build(BuildContext context) {
    final strings = ImportSetupStrings.of(context);
    final step = this.step;
    final hidesAmounts = context.watch<PrivacyProvider>().hidden;
    if (step is TemplateStep) return _buildTemplate(step, strings);
    return ImportSetupPage(
      navigation: navigation,
      question: strings.question(
        step,
        setup.kind,
        typeValue: choices[ImportChoice.typeValue],
      ),
      explanation: _explanation(step, strings),
      slivers: step is FileStep
          ? _buildFile(strings, hidesAmounts: hidesAmounts)
          : [_buildOptions(step, strings, hidesAmounts: hidesAmounts)],
    );
  }

  String? _explanation(SetupStep step, ImportSetupStrings strings) => switch (step) {
        FileStep() => [
            if (reason case final reason?) strings.notReadAsIs(reason),
            if (strings.neededHeaders(setup.kind) case final headers?) headers,
            strings.fileExplanation,
          ].join('\n\n'),
        ColumnStep(:final field) => field.isRequired ? null : strings.optional,
        DateFormatStep() => '${_samplesOf('date', strings)}\n${strings.dateFormatExplanation}',
        NumberFormatStep(:final amountField) ||
        SignStep(:final amountField) =>
          _samplesOf(amountField, strings),
        TypeColumnStep() => strings.typeColumnExplanation,
        TypeValueStep() => strings.typeValueExplanation,
        _ => null,
      };

  String _samplesOf(String field, ImportSetupStrings strings) {
    final column = setup.columnNamed(choices[ImportChoice.columnOf(field)]);
    return strings.samples(_joined(column?.samples ?? const [], strings));
  }

  static String _joined(List<String> samples, ImportSetupStrings strings) =>
      samples.isEmpty ? strings.noSamples : samples.join(' · ');

  static final _number = RegExp(r'^\D{0,5}\d[\d.,\s\u0027\u2019]*\D{0,5}$');

  static String _samplesIn(
    FileColumn column,
    ImportSetupStrings strings, {
    required bool hidesAmounts,
  }) {
    final hasDates = column.dateFormats.isNotEmpty;
    return _joined(
      [
        for (final sample in column.samples)
          MoneyMasker.mask(sample, hidden: hidesAmounts && !hasDates && _number.hasMatch(sample)),
      ],
      strings,
    );
  }

  Widget _buildTemplate(TemplateStep step, ImportSetupStrings strings) => ImportSetupPage(
        navigation: navigation,
        question: strings.templateQuestion,
        explanation:
            strings.templateExplanation(DateFormat.yMMMd(deviceLocale).format(step.date)),
        nextLabel: strings.answerMyself,
        secondaryAction: OutlinedButton(
          onPressed: navigation.isBusy ? null : onTemplateTaken,
          child: Text(strings.useTemplate),
        ),
        slivers: const [],
      );

  Widget _buildOptions(
    SetupStep step,
    ImportSetupStrings strings, {
    required bool hidesAmounts,
  }) {
    final options = _optionsOf(step, strings, hidesAmounts: hidesAmounts);
    final selected = _selectedIn(step);
    return RowSection.builder(
      rowCount: options.length,
      rowBuilder: (_, index) {
        final option = options[index];
        final subtitle = option.subtitle;
        return RadioListTile<String?>(
          value: option.value,
          groupValue: selected,
          title: Text(option.title),
          subtitle: subtitle == null ? null : Text(subtitle),
          onChanged: navigation.isBusy
              ? null
              : (_) => onAnswered(_answersOf(step, option.value)),
        );
      },
    );
  }

  List<_Option> _optionsOf(
    SetupStep step,
    ImportSetupStrings strings, {
    required bool hidesAmounts,
  }) =>
      switch (step) {
        ColumnStep(:final field) => [
            for (final column in setup.columns)
              _columnOption(column, strings, hidesAmounts: hidesAmounts),
            if (!field.isRequired) (value: null, title: strings.none, subtitle: null),
          ],
        DateFormatStep() => [
            for (final format in _dateFormats)
              (value: format.format, title: format.label, subtitle: null),
          ],
        NumberFormatStep() => [
            for (final format in setup.numberFormats) (value: format, title: format, subtitle: null),
          ],
        SignStep(:final canUseColumn) => [
            (
              value: ImportChoice.incomePositive,
              title: strings.positiveSigns(setup.kind),
              subtitle: null,
            ),
            (
              value: ImportChoice.incomeNegative,
              title: strings.negativeSigns(setup.kind),
              subtitle: null,
            ),
            if (canUseColumn)
              (value: ImportChoice.byColumn, title: strings.signsInColumn, subtitle: null),
          ],
        TypeColumnStep() => [
            for (final column in setup.columns)
              if (column.distinctValues != null)
                _columnOption(column, strings, hidesAmounts: hidesAmounts),
          ],
        TypeValueStep() => [
            for (final value in _typeValues)
              if (value.isNotEmpty) (value: value, title: value, subtitle: null),
          ],
        TypeMeaningStep() => [
            (value: ImportChoice.incomePositive, title: strings.isIncome, subtitle: null),
            (value: ImportChoice.incomeNegative, title: strings.isExpense, subtitle: null),
          ],
        _ => const [],
      };

  static _Option _columnOption(
    FileColumn column,
    ImportSetupStrings strings, {
    required bool hidesAmounts,
  }) =>
      (
        value: column.name,
        title: column.name,
        subtitle: _samplesIn(column, strings, hidesAmounts: hidesAmounts),
      );

  List<ImportDateFormat> get _dateFormats {
    final fitting =
        setup.columnNamed(choices[ImportChoice.columnOf('date')])?.dateFormats ?? const {};
    if (fitting.isEmpty) return setup.dateFormats;
    return setup.dateFormats.where((format) => fitting.contains(format.format)).toList();
  }

  List<String> get _typeValues =>
      setup.columnNamed(choices[ImportChoice.typeColumn])?.distinctValues ?? const [];

  String? _selectedIn(SetupStep step) => switch (step) {
        SignStep(canUseColumn: true) => switch (choices[ImportChoice.signSource]) {
            ImportChoice.byColumn => ImportChoice.byColumn,
            ImportChoice.bySign => choices[ImportChoice.signs],
            _ => null,
          },
        _ => choices[_choiceOf(step)],
      };

  static String? _choiceOf(SetupStep step) => switch (step) {
        ColumnStep(:final field) => ImportChoice.columnOf(field.name),
        DateFormatStep() => ImportChoice.dateFormat,
        NumberFormatStep() => ImportChoice.numberFormat,
        SignStep() => ImportChoice.signs,
        TypeColumnStep() => ImportChoice.typeColumn,
        TypeValueStep() => ImportChoice.typeValue,
        TypeMeaningStep() => ImportChoice.typeMeaning,
        _ => null,
      };

  ImportChoices _answersOf(SetupStep step, String? value) {
    if (step is SignStep && step.canUseColumn) {
      final usesColumn = value == ImportChoice.byColumn;
      return {
        ImportChoice.signSource: usesColumn ? ImportChoice.byColumn : ImportChoice.bySign,
        if (!usesColumn) ImportChoice.signs: value,
      };
    }
    final choice = _choiceOf(step);
    return {if (choice != null) choice: value};
  }

  List<Widget> _buildFile(ImportSetupStrings strings, {required bool hidesAmounts}) {
    final skipsLines = setup.formats.contains('rows_to_skip');
    final isLocked = navigation.isBusy;
    void readAgain({String? separator, int? skippedLines}) => onFileReadAgain(
          separator: separator ?? setup.separator,
          skippedLines: skippedLines ?? setup.skippedLines,
        );

    return [
      RowSection.builder(
        rowCount: setup.columns.length,
        rowBuilder: (_, index) {
          final column = setup.columns[index];
          return ListTile(
            title: Text(column.name),
            subtitle: Text(_samplesIn(column, strings, hidesAmounts: hidesAmounts)),
          );
        },
      ),
      RowSection(
        title: strings.separator,
        rows: [
          for (final (separator, name) in [(',', strings.comma), (';', strings.semicolon)])
            RadioListTile<String>(
              value: separator,
              groupValue: setup.separator,
              title: Text('$name ( $separator )'),
              onChanged: isLocked ? null : (_) => readAgain(separator: separator),
            ),
        ],
      ),
      if (skipsLines)
        SliverPadding(
          padding: const EdgeInsets.only(top: SureSpacing.xl),
          sliver: RowSection(
            rows: [
              ListTile(
                title: Text(strings.skippedLines),
                subtitle: Text('${setup.skippedLines}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove),
                      tooltip: strings.fewerLines,
                      onPressed: isLocked || setup.skippedLines == 0
                          ? null
                          : () => readAgain(skippedLines: setup.skippedLines - 1),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add),
                      tooltip: strings.moreLines,
                      onPressed:
                          isLocked ? null : () => readAgain(skippedLines: setup.skippedLines + 1),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ];
  }
}
