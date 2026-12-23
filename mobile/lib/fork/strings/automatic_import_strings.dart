import '../api/fork_api_client.dart';
import 'import_export_strings.dart';

class AutomaticImportStrings extends ImportExportStrings {
  const AutomaticImportStrings(super.locale);
  AutomaticImportStrings.of(super.context) : super.of();

  @override
  String get title => text(en: 'CSV import', de: 'CSV-Import');
  String get subtitle => text(en: 'Transactions from a file', de: 'Transaktionen aus einer Datei');
  String get chooseFile => text(en: 'Choose CSV file', de: 'CSV-Datei wählen');
  String get explanation => text(
        en: 'The app imports transactions from files that need no further choices: a '
            'transactions.csv from a Sure export, left as it is, or a file with the columns date, '
            'amount, name, currency, category, tags, account and notes in this order. Only date and '
            'amount are required, and expenses are negative. For any other file use Sure in the browser.',
        de: 'Die App importiert Transaktionen aus Dateien, bei denen nichts auszuwählen ist: eine '
            'unveränderte transactions.csv aus einem Sure-Export oder eine Datei mit den Spalten '
            'date, amount, name, currency, category, tags, account und notes in dieser Reihenfolge. '
            'Nur date und amount sind Pflicht, Ausgaben sind negativ. Für jede andere Datei nutz Sure im Browser.',
      );
  String get earlierImports => text(en: 'Transaction imports', de: 'Transaktionsimporte');
  String get empty => text(en: 'No imports yet', de: 'Noch keine Importe vorhanden');

  String get waiting => text(en: 'Not imported yet', de: 'Noch nicht importiert');
  String get running => text(en: 'In progress', de: 'Wird ausgeführt');
  String get completed => text(en: 'Complete', de: 'Abgeschlossen');
  String get failed => text(en: 'Failed', de: 'Fehlgeschlagen');
  String get reverting => text(en: 'Being reverted', de: 'Wird rückgängig gemacht');
  String get revertFailed => text(en: 'Reverting failed', de: 'Rückgängig machen fehlgeschlagen');

  String get wrongType => text(en: 'Choose a CSV file', de: 'Wähl eine CSV-Datei');
  String get accountHint => text(
        en: 'The file does not say which of your accounts it belongs to',
        de: 'Aus der Datei geht nicht hervor, zu welchem deiner Konten sie gehört',
      );
  String get uploadUncertain => text(
        en: 'No answer from the server. Nothing was imported. Just choose the file again.',
        de: 'Keine Antwort vom Server. Importiert wurde nichts. Wähl die Datei einfach noch einmal.',
      );
  String get needsWebTitle => text(
        en: 'This file needs the browser',
        de: 'Für diese Datei brauchst du den Browser',
      );
  String get needsWeb => text(
        en: 'This import needs choices that only Sure in the browser offers.',
        de: 'Bei diesem Import ist etwas auszuwählen, das geht nur mit Sure im Browser.',
      );

  /// Why a file was refused, null when it was for another reason.
  String? refusal(ForkApiException error) => switch (error.errorCode) {
        'columns_unclear' => text(
            en: 'Its columns have to be assigned, or it is a Sure export with changed columns.',
            de: 'Ihre Spalten müssen zugeordnet werden, oder es ist ein Sure-Export mit geänderten '
                'Spalten.',
          ),
        'date_format_unclear' => text(
            en: 'Its dates can be read in more than one way or not at all. $_resavedHint',
            de: 'Ihre Datumsangaben sind mehrdeutig oder nicht lesbar. $_resavedHint',
          ),
        'number_format_unclear' => text(
            en: 'Its amounts can be read in more than one way or not at all. $_resavedHint',
            de: 'Ihre Beträge sind mehrdeutig oder nicht lesbar. $_resavedHint',
          ),
        'accounts_unclear' => text(
            en: 'Its accounts have to be assigned.',
            de: 'Ihre Konten müssen zugeordnet werden.',
          ),
        'categories_or_tags_unknown' => text(
            en: 'It has categories or tags that do not exist yet, and guests cannot create any.',
            de: 'Sie enthält Kategorien oder Tags, die es noch nicht gibt, und Gäste können keine '
                'anlegen.',
          ),
        'invalid_rows' => text(
            en: 'Some rows are incomplete or have invalid values.',
            de: 'Einige Zeilen sind unvollständig oder enthalten ungültige Werte.',
          ),
        _ => null,
      };
  String get _resavedHint => text(
        en: 'A spreadsheet program changes dates and amounts when it saves a Sure export. In that '
            'case choose the original file.',
        de: 'Eine Tabellenkalkulation ändert Datumsangaben und Beträge, wenn sie einen Sure-Export '
            'speichert. Wähl in dem Fall die Originaldatei.',
      );
  String get _alreadyImporting => text(
        en: 'The same file is being imported right now. Wait until that is done.',
        de: 'Dieselbe Datei wird gerade importiert. Warte, bis das fertig ist.',
      );
  String get _unreadable => text(
        en: 'This is not a CSV file with a header and at least one row',
        de: 'Das ist keine CSV-Datei mit Kopfzeile und mindestens einer Zeile',
      );
  String get _tooManyRows => text(
        en: 'The file has too many rows. Split it into smaller ones.',
        de: 'Die Datei hat zu viele Zeilen. Teil sie in kleinere auf.',
      );
  String get _noRights => text(
        en: 'You cannot change all accounts of this import',
        de: 'Du kannst nicht alle Konten dieses Imports ändern',
      );
  String get _alreadyPublished => text(
        en: 'This import has already been carried out',
        de: 'Dieser Import wurde schon ausgeführt',
      );

  String get previewTitle => text(en: 'Will be imported', de: 'Das wird importiert');
  String get nothingImportedYet => text(
        en: 'Nothing has been imported yet. Check especially whether income and expenses are the '
            'right way round.',
        de: 'Noch ist nichts importiert. Prüf vor allem, ob Einnahmen und Ausgaben richtig herum '
            'sind.',
      );
  String transactions(int count) => text(
        en: count == 1 ? '1 transaction' : '$count transactions',
        de: count == 1 ? '1 Transaktion' : '$count Transaktionen',
      );
  String get period => text(en: 'Period', de: 'Zeitraum');
  String get income => text(en: 'Income', de: 'Einnahmen');
  String get expenses => text(en: 'Expenses', de: 'Ausgaben');
  String get newAccount => text(en: 'New account', de: 'Neues Konto');
  String get newCategories => text(en: 'New categories', de: 'Neue Kategorien');
  String get newTags => text(en: 'New tags', de: 'Neue Tags');
  String get firstTransactions => text(en: 'First transactions', de: 'Erste Transaktionen');
  String updatedHint(int count) => text(
        en: count == 1
            ? '1 transaction is already in the account and is updated, not added again.'
            : '$count transactions are already in the account and are updated, not added again.',
        de: count == 1
            ? '1 Transaktion gibt es im Konto schon. Sie wird aktualisiert und nicht noch einmal '
                'angelegt.'
            : '$count Transaktionen gibt es im Konto schon. Sie werden aktualisiert und nicht noch '
                'einmal angelegt.',
      );
  String doubledTitle(int count) => text(
        en: count == 1
            ? '1 transaction will be there twice'
            : '$count transactions will be there twice',
        de: count == 1
            ? '1 Transaktion wird es doppelt geben'
            : '$count Transaktionen wird es doppelt geben',
      );
  String get doubledExplanation => text(
        en: 'They are already in the account, from a bank connection or as part of a split. The '
            'import adds them once more, and balances and budgets count them twice.',
        de: 'Sie stehen schon im Konto, aus einer Bankverbindung oder als Teil einer Aufteilung. Der '
            'Import legt sie noch einmal an, und Salden und Budgets zählen sie doppelt.',
      );
  String get publishAnyway => text(en: 'Import anyway', de: 'Trotzdem importieren');
  String get publish => text(en: 'Import', de: 'Importieren');
  String get discard => text(en: 'Discard', de: 'Verwerfen');
  String get discardQuestion => text(en: 'Discard this import?', de: 'Diesen Import verwerfen?');
  String get discardExplanation => text(
        en: 'The uploaded file is deleted. Nothing has been imported from it.',
        de: 'Die hochgeladene Datei wird gelöscht. Importiert wurde daraus nichts.',
      );

  String get runningHint => text(
        en: 'Your server is importing the file. You can leave this screen.',
        de: 'Dein Server importiert die Datei. Du kannst diese Seite verlassen.',
      );
  String get takesLong => text(
        en: 'This takes unusually long. Look in again later.',
        de: 'Das dauert ungewöhnlich lange. Sieh später noch einmal nach.',
      );
  String importedOf(int added, int total) => text(
        en: '$added of ${transactions(total)} added, the others were already there and updated',
        de: '$added von ${transactions(total)} neu angelegt, die übrigen gab es schon und wurden '
            'aktualisiert',
      );
  String get updatingData => text(
        en: 'Balances are still being calculated',
        de: 'Salden werden noch berechnet',
      );
  String get balancesOverdue => text(
        en: 'The balances could not be updated yet. Pull down on the overview to load them.',
        de: 'Die Salden konnten noch nicht aktualisiert werden. Zieh die Übersicht nach unten, um sie '
            'zu laden.',
      );
  String get failedHint => text(
        en: 'No transactions were added. The server says:',
        de: 'Es wurden keine Transaktionen angelegt. Der Server meldet:',
      );
  String get failedAfterwards => text(
        en: 'The transactions were imported, but the import did not finish. Balances may be old. Try '
            'again to finish it, nothing is added twice. The server says:',
        de: 'Die Transaktionen wurden importiert, aber der Import wurde nicht fertig. Salden sind '
            'vielleicht alt. Versuch es noch einmal, um ihn abzuschließen, doppelt angelegt wird '
            'dabei nichts. Der Server meldet:',
      );
  String get publishUncertain => text(
        en: 'No answer from the server. Try again, nothing is imported twice.',
        de: 'Keine Antwort vom Server. Versuch es noch einmal, doppelt importiert wird nichts.',
      );

  @override
  String failure(ForkApiException error, {String? fallback}) => switch (error.errorCode) {
        'forbidden' => _noRights,
        'unreadable_file' => _unreadable,
        'invalid_file_type' => wrongType,
        'too_many_rows' => _tooManyRows,
        'already_importing' => _alreadyImporting,
        'already_published' => _alreadyPublished,
        'not_publishable' => needsWeb,
        _ => super.failure(error, fallback: fallback),
      };
}
