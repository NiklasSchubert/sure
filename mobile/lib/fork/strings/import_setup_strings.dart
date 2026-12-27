import 'package:flutter/widgets.dart';

import '../api/fork_api_client.dart';
import '../import_setup.dart';
import '../import_setup_steps.dart';
import 'automatic_import_strings.dart';

/// The pages that set up an import, one question each.
class ImportSetupStrings extends AutomaticImportStrings {
  const ImportSetupStrings(super.locale);
  ImportSetupStrings.of(super.context) : super.of();

  String get next => text(en: 'Next', de: 'Weiter');
  String get leave => text(en: 'Continue later', de: 'Später weitermachen');
  String get none => text(en: 'None of them', de: 'Keine davon');
  String get readAgainTitle => text(
        en: 'Read the rows again?',
        de: 'Zeilen neu einlesen?',
      );
  String get readAgainExplanation => text(
        en: 'You changed something. The rows are read from the file again, so corrections, left out '
            'rows and assignments are lost.',
        de: 'Du hast etwas geändert. Die Zeilen werden neu aus der Datei gelesen. Korrekturen, '
            'ausgelassene Zeilen und Zuordnungen gehen dabei verloren.',
      );
  String get readAgain => text(en: 'Read again', de: 'Neu einlesen');

  // What the file holds
  String get templateQuestion => text(
        en: 'Use the settings of your last import?',
        de: 'Einstellungen deines letzten Imports übernehmen?',
      );
  String templateExplanation(String date) => text(
        en: 'On $date you imported a file of this kind. If this one comes from the same source, you '
            'do not have to answer the questions again.',
        de: 'Am $date hast du eine Datei dieser Art importiert. Kommt diese aus derselben Quelle, '
            'musst du die Fragen nicht noch einmal beantworten.',
      );
  String get useTemplate => text(en: 'Use them', de: 'Übernehmen');
  String get answerMyself => text(en: 'Answer the questions', de: 'Fragen selbst beantworten');

  String get fileQuestion => text(
        en: 'Are these the columns of your file?',
        de: 'Sind das die Spalten deiner Datei?',
      );
  String get fileExplanation => text(
        en: 'If names or values are mixed up, change how the file is read.',
        de: 'Wenn Namen oder Werte durcheinander sind, ändere, wie die Datei gelesen wird.',
      );
  String notReadAsIs(String refusal) => text(
        en: 'Sure cannot import this file without your answers. $refusal',
        de: 'Sure kann diese Datei nicht ohne deine Antworten importieren. $refusal',
      );

  /// What the columns must be called where there is no choice of columns.
  String? neededHeaders(ImportKind kind) => switch (kind) {
        ImportKind.categories => _neededName('color, parent_category, lucide_icon'),
        ImportKind.merchants => _neededName('color, website_url'),
        _ => null,
      };
  String _neededName(String optional) => text(
        en: 'The file needs a column called "name". It can also have these: $optional.',
        de: 'Die Datei braucht eine Spalte mit dem Namen „name“. Möglich sind außerdem: $optional.',
      );
  String get separator => text(en: 'Values are separated by', de: 'Werte sind getrennt durch');
  String get comma => text(en: 'Comma', de: 'Komma');
  String get semicolon => text(en: 'Semicolon', de: 'Semikolon');
  String get skippedLines => text(
        en: 'Lines above the column names',
        de: 'Zeilen über den Spaltennamen',
      );
  String get fewerLines => text(en: 'One line fewer', de: 'Eine Zeile weniger');
  String get moreLines => text(en: 'One line more', de: 'Eine Zeile mehr');
  String tooManyRowsFor(int limit) => text(
        en: 'The file has more than $limit rows. Split it into smaller ones.',
        de: 'Die Datei hat mehr als $limit Zeilen. Teil sie in kleinere auf.',
      );

  String columnQuestion(ImportKind kind, String field) => text(
        en: 'Which column holds this: ${fieldName(kind, field)}?',
        de: 'In welcher Spalte steht das: ${fieldName(kind, field)}?',
      );
  String get optional => text(
        en: 'You can leave this out.',
        de: 'Das kannst du auch weglassen.',
      );
  String get noSamples => text(en: 'No values', de: 'Keine Werte');

  String get dateFormatQuestion => text(
        en: 'How are the dates written?',
        de: 'Wie sind die Datumsangaben geschrieben?',
      );
  String get dateFormatExplanation => text(
        en: 'D is the day, M the month and Y the year.',
        de: 'D ist der Tag, M der Monat und Y das Jahr.',
      );
  String get numberFormatQuestion => text(
        en: 'How are the numbers written?',
        de: 'Wie sind die Zahlen geschrieben?',
      );
  String samples(String samples) => text(en: 'In the file: $samples', de: 'In der Datei: $samples');

  String signQuestion(ImportKind kind) => kind == ImportKind.trades
      ? text(
          en: 'How does the file show buys and sells?',
          de: 'Wie zeigt die Datei Käufe und Verkäufe?',
        )
      : text(
          en: 'How does the file show income and expenses?',
          de: 'Wie zeigt die Datei Einnahmen und Ausgaben?',
        );
  String positiveSigns(ImportKind kind) => kind == ImportKind.trades
      ? text(en: 'Buys are positive, sells negative', de: 'Käufe sind positiv, Verkäufe negativ')
      : text(
          en: 'Income is positive, expenses negative',
          de: 'Einnahmen sind positiv, Ausgaben negativ',
        );
  String negativeSigns(ImportKind kind) => kind == ImportKind.trades
      ? text(en: 'Buys are negative, sells positive', de: 'Käufe sind negativ, Verkäufe positiv')
      : text(
          en: 'Income is negative, expenses positive',
          de: 'Einnahmen sind negativ, Ausgaben positiv',
        );
  String get signsInColumn => text(
        en: 'Another column tells them apart',
        de: 'Das steht in einer anderen Spalte',
      );
  String get typeColumnQuestion => text(
        en: 'Which column tells income from expenses?',
        de: 'Welche Spalte unterscheidet Einnahmen und Ausgaben?',
      );
  String get typeColumnExplanation => text(
        en: 'It holds words like "Credit" and "Debit". Columns with many different values are not '
            'offered.',
        de: 'Darin stehen Wörter wie „Gutschrift“ und „Lastschrift“. Spalten mit vielen '
            'verschiedenen Werten stehen nicht zur Wahl.',
      );
  String get typeValueQuestion => text(
        en: 'Pick one of its values',
        de: 'Wähl einen ihrer Werte',
      );
  String get typeValueExplanation => text(
        en: 'Next you say what it stands for. All other values then mean the opposite.',
        de: 'Danach sagst du, wofür er steht. Alle anderen Werte bedeuten dann das Gegenteil.',
      );
  String typeMeaningQuestion(String value) =>
      text(en: 'What does "$value" stand for?', de: 'Wofür steht „$value“?');
  String get isIncome => text(en: 'Income', de: 'Einnahme');
  String get isExpense => text(en: 'Expense', de: 'Ausgabe');
  String get emptyValue => text(en: '(empty)', de: '(leer)');

  // The rows
  String get rowsTitle => text(en: 'Check the rows', de: 'Zeilen prüfen');
  String rowsRead(int count) => text(
        en: count == 1 ? '1 row was read.' : '$count rows were read.',
        de: count == 1 ? '1 Zeile wurde gelesen.' : '$count Zeilen wurden gelesen.',
      );
  String invalidRows(int count) => text(
        en: count == 1
            ? '1 row has a problem. Correct it or leave it out.'
            : '$count rows have a problem. Correct them or leave them out.',
        de: count == 1
            ? '1 Zeile hat ein Problem. Korrigier sie oder lass sie aus.'
            : '$count Zeilen haben ein Problem. Korrigier sie oder lass sie aus.',
      );
  String get withProblems => text(en: 'With problems', de: 'Mit Problemen');
  String get allRows => text(en: 'All rows', de: 'Alle Zeilen');
  String get noProblems => text(en: 'No row has a problem', de: 'Keine Zeile hat ein Problem');
  String get noRows => text(en: 'No rows are left', de: 'Es sind keine Zeilen mehr übrig');
  String rowNumber(int number) => text(en: 'Row $number', de: 'Zeile $number');
  String problemWith(String fields) => text(en: 'Check: $fields', de: 'Prüf: $fields');
  String get extraValues => text(
        en: 'More values than columns',
        de: 'Mehr Werte als Spalten',
      );
  String get extraValuesExplanation => text(
        en: 'The file has more values in this row than columns, so some may be in the wrong place. '
            'Compare all of them with your file and enter what is missing.',
        de: 'Die Datei hat in dieser Zeile mehr Werte als Spalten, einige stehen also vielleicht an '
            'der falschen Stelle. Vergleich alle mit deiner Datei und trag Fehlendes ein.',
      );
  String get enterNumber => text(en: 'Enter a number', de: 'Gib eine Zahl ein');
  String enterDate(String format) => text(
        en: 'A day in the past, written like $format',
        de: 'Ein vergangener Tag, geschrieben wie $format',
      );
  String get leaveOut => text(en: 'Leave row out', de: 'Zeile auslassen');
  String leaveOutQuestion(int number) =>
      text(en: 'Leave row $number out?', de: 'Zeile $number auslassen?');
  String get leaveOutExplanation => text(
        en: 'It is not imported. Your file stays as it is.',
        de: 'Sie wird nicht importiert. Deine Datei bleibt, wie sie ist.',
      );
  String get stillInvalid => text(
        en: 'The row still has a problem',
        de: 'Die Zeile hat noch ein Problem',
      );

  // Where the values go
  String mappingQuestion(String step) => switch (step) {
        'categories' => text(
            en: 'Which categories do they become?',
            de: 'Welche Kategorien werden daraus?',
          ),
        'tags' => text(en: 'Which tags do they become?', de: 'Welche Tags werden daraus?'),
        'accounts' => text(
            en: 'Which accounts do they belong to?',
            de: 'Zu welchen Konten gehören sie?',
          ),
        _ => text(
            en: 'What kinds of accounts are these?',
            de: 'Was für Konten sind das?',
          ),
      };
  String openValues(int count) => text(
        en: count == 1 ? '1 value still needs a choice.' : '$count values still need a choice.',
        de: count == 1
            ? 'Für 1 Wert fehlt noch eine Auswahl.'
            : 'Für $count Werte fehlt noch eine Auswahl.',
      );
  String unassignedRows(int count) => text(
        en: count == 1 ? '1 row without a value' : '$count rows without a value',
        de: count == 1 ? '1 Zeile ohne Angabe' : '$count Zeilen ohne Angabe',
      );
  String get needsChoice => text(en: 'Choose', de: 'Bitte wählen');
  String get staysEmpty => text(en: 'Stays empty', de: 'Bleibt leer');
  String get createNew => text(en: 'Create new', de: 'Neu anlegen');
  String get leaveEmpty => text(en: 'Leave empty', de: 'Leer lassen');
  String get search => text(en: 'Search', de: 'Suchen');
  String get nothingFound => text(en: 'Nothing found', de: 'Nichts gefunden');
  String get guestsCannotCreate => text(
        en: 'Guests cannot create any. Choose one that exists or leave it empty.',
        de: 'Gäste können keine anlegen. Wähl einen vorhandenen Eintrag oder lass es leer.',
      );

  /// Terms as on the web, by the server's name.
  String accountType(String type) => switch (type) {
        'Depository' => text(en: 'Bank account', de: 'Bankkonto'),
        'Investment' => text(en: 'Investment', de: 'Investment'),
        'Crypto' => text(en: 'Crypto', de: 'Krypto'),
        'Property' => text(en: 'Property', de: 'Immobilie'),
        'Vehicle' => text(en: 'Vehicle', de: 'Fahrzeug'),
        'OtherAsset' => text(en: 'Other asset', de: 'Sonstiges Vermögen'),
        'CreditCard' => text(en: 'Credit card', de: 'Kreditkarte'),
        'Loan' => text(en: 'Loan', de: 'Darlehen'),
        'OtherLiability' => text(en: 'Other liability', de: 'Sonstige Verbindlichkeit'),
        _ => type,
      };

  String fieldName(ImportKind kind, String field) => switch (field) {
        'date' => kind == ImportKind.accounts
            ? text(en: 'Date of the balance', de: 'Datum des Saldos')
            : text(en: 'Date', de: 'Datum'),
        'amount' => kind == ImportKind.accounts
            ? text(en: 'Balance', de: 'Saldo')
            : text(en: 'Amount', de: 'Betrag'),
        'name' => text(en: 'Name', de: 'Name'),
        'currency' => text(en: 'Currency', de: 'Währung'),
        'category' => text(en: 'Category', de: 'Kategorie'),
        'tags' => text(en: 'Tags', de: 'Tags'),
        'account' => text(en: 'Account', de: 'Konto'),
        'notes' => text(en: 'Notes', de: 'Notizen'),
        'qty' => text(en: 'Quantity', de: 'Stückzahl'),
        'ticker' => text(en: 'Ticker', de: 'Ticker'),
        'price' => text(en: 'Price', de: 'Kurs'),
        'exchange_operating_mic' => text(en: 'Exchange code', de: 'Börsenkürzel'),
        'entity_type' => text(en: 'Account type', de: 'Kontotyp'),
        'category_parent' => text(en: 'Parent category', de: 'Übergeordnete Kategorie'),
        'category_color' || 'merchant_color' => text(en: 'Color', de: 'Farbe'),
        'category_icon' => text(en: 'Icon', de: 'Symbol'),
        'merchant_website' => text(en: 'Website', de: 'Website'),
        'resource_type' => text(en: 'Applies to', de: 'Gilt für'),
        'active' => text(en: 'Active', de: 'Aktiv'),
        'effective_date' => text(en: 'Valid from', de: 'Gültig ab'),
        'conditions' => text(en: 'Conditions', de: 'Bedingungen'),
        'actions' => text(en: 'Actions', de: 'Aktionen'),
        'rule_group' => text(en: 'Group', de: 'Gruppe'),
        _ => field,
      };

  /// How a file may call [field], for recognizing its column.
  static Set<String> namesOf(ImportKind kind, String field) => {
        const ImportSetupStrings(Locale('en')).fieldName(kind, field),
        const ImportSetupStrings(Locale('de')).fieldName(kind, field),
      };

  String question(SetupStep step, ImportKind kind, {String? typeValue}) => switch (step) {
        TemplateStep() => templateQuestion,
        FileStep() => fileQuestion,
        ColumnStep(:final field) => columnQuestion(kind, field.name),
        DateFormatStep() => dateFormatQuestion,
        NumberFormatStep() => numberFormatQuestion,
        SignStep() => signQuestion(kind),
        TypeColumnStep() => typeColumnQuestion,
        TypeValueStep() => typeValueQuestion,
        TypeMeaningStep() => typeMeaningQuestion(_shown(typeValue)),
        RowsStep() => rowsTitle,
        MappingStep(:final name) => mappingQuestion(name),
      };

  String _shown(String? value) => value == null || value.isEmpty ? emptyValue : value;

  @override
  String failure(ForkApiException error, {String? fallback}) => switch (error.errorCode) {
        'no_template' => text(
            en: 'There is no earlier import to take the settings from',
            de: 'Es gibt keinen früheren Import, von dem sich Einstellungen übernehmen lassen',
          ),
        'unknown_target' => text(
            en: 'This choice no longer exists. Choose another one.',
            de: 'Diese Auswahl gibt es nicht mehr. Wähl eine andere.',
          ),
        'missing_columns' => text(
            en: 'The file has no column called "name". Rename one in the file and choose it again.',
            de: 'Die Datei hat keine Spalte mit dem Namen „name“. Benenn eine in der Datei um und '
                'wähl sie noch einmal.',
          ),
        'duplicate_columns' => text(
            en: 'Several columns have the same name. Rename them in the file and choose it again.',
            de: 'Mehrere Spalten heißen gleich. Benenn sie in der Datei um und wähl sie noch einmal.',
          ),
        'validation_failed' => text(
            en: 'Your server does not accept this. Check the columns and formats.',
            de: 'Dein Server nimmt das nicht an. Prüf die Spalten und Formate.',
          ),
        _ => super.failure(error, fallback: fallback),
      };
}
