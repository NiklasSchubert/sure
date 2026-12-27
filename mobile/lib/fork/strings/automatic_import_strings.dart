import '../api/fork_api_client.dart';
import '../automatic_import.dart';
import 'import_export_strings.dart';

class AutomaticImportStrings extends ImportExportStrings {
  const AutomaticImportStrings(super.locale);
  AutomaticImportStrings.of(super.context) : super.of();

  @override
  String get title => text(en: 'CSV import', de: 'CSV-Import');
  String get subtitle => text(
        en: 'Transactions, accounts, categories and more',
        de: 'Transaktionen, Konten, Kategorien und mehr',
      );
  String get newImport => text(en: 'New import', de: 'Neuer Import');
  String get explanation => text(
        en: 'Choose a CSV file and say what is in it. Nothing is imported before you have seen what '
            'will happen.',
        de: 'Wähl eine CSV-Datei und sag, was darin steht. Importiert wird erst, wenn du gesehen '
            'hast, was passiert.',
      );
  String get kindQuestion => text(en: 'What is in the file?', de: 'Was steht in der Datei?');
  String get otherKinds => text(en: 'Something else', de: 'Etwas anderes');
  String get otherKindsHint => text(
        en: 'Monarch, Quicken (QIF), a full Sure export or a PDF. This only works in the browser.',
        de: 'Monarch, Quicken (QIF), ein vollständiger Sure-Export oder ein PDF. Das geht nur im '
            'Browser.',
      );
  String get notForGuests => text(
        en: 'Guests cannot import this',
        de: 'Gäste können das nicht importieren',
      );
  String get kindUnsupported => text(
        en: 'Your server can only do this in the browser',
        de: 'Das kann dein Server nur im Browser',
      );

  /// The kind of an import by the server's name.
  String kindName(String type) => switch (type) {
        'TransactionImport' => text(en: 'Transactions', de: 'Transaktionen'),
        'TradeImport' => text(en: 'Trades', de: 'Wertpapiergeschäfte'),
        'AccountImport' => text(en: 'Accounts', de: 'Konten'),
        'CategoryImport' => text(en: 'Categories', de: 'Kategorien'),
        'MerchantImport' => text(en: 'Merchants', de: 'Händler'),
        'RuleImport' => text(en: 'Rules', de: 'Regeln'),
        'MintImport' => 'Mint',
        'ActualImport' => 'Actual Budget',
        'YnabImport' => 'YNAB',
        'MonarchImport' => 'Monarch',
        'QifImport' => 'Quicken (QIF)',
        'SureImport' => text(en: 'Sure export', de: 'Sure-Export'),
        'PdfImport' => 'PDF',
        _ => text(en: 'Import', de: 'Import'),
      };
  String rowCount(String type, int count) => switch (type) {
        'TransactionImport' || 'MintImport' || 'ActualImport' || 'YnabImport' => transactions(count),
        _ => text(
            en: count == 1 ? '1 row' : '$count rows',
            de: count == 1 ? '1 Zeile' : '$count Zeilen',
          ),
      };
  String countedRecords(String records) => switch (records) {
        'transactions' => text(en: 'Transactions', de: 'Transaktionen'),
        'accounts' => text(en: 'Accounts', de: 'Konten'),
        'categories' => text(en: 'Categories', de: 'Kategorien'),
        'tags' => text(en: 'Tags', de: 'Tags'),
        'rules' => text(en: 'Rules', de: 'Regeln'),
        'merchants' => text(en: 'Merchants', de: 'Händler'),
        _ => records,
      };
  String get earlierImports => text(en: 'Your imports', de: 'Deine Importe');
  String get showMore => text(en: 'Show more', de: 'Mehr anzeigen');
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
  String get noRights => text(
        en: 'You do not have the rights for this. You may lack access to an account, or a guest '
            'would create categories, tags, merchants or rules.',
        de: 'Dafür fehlen dir die Rechte. Vielleicht kannst du ein Konto nicht ändern, oder ein Gast '
            'würde Kategorien, Tags, Händler oder Regeln anlegen.',
      );
  String get _onlyWeb => text(
        en: 'This kind of import only works in the browser',
        de: 'Diese Art von Import geht nur im Browser',
      );
  String get _notUndoable => text(
        en: 'Only a finished import can be undone',
        de: 'Nur ein abgeschlossener Import lässt sich rückgängig machen',
      );
  String get _stillRunning => text(
        en: 'The import may still be running. Try again in an hour.',
        de: 'Der Import läuft vielleicht noch. Versuch es in einer Stunde erneut.',
      );
  String get _notDeletable => text(
        en: 'Undo a finished import first, and wait for one that is running',
        de: 'Mach einen abgeschlossenen Import zuerst rückgängig und warte, solange einer läuft',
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
  String get checkCounts => text(
        en: 'Nothing has been imported yet. This is what the import creates.',
        de: 'Noch ist nichts importiert. Das legt der Import an.',
      );
  String get choicesOpen => text(
        en: 'A few questions about this file are still open',
        de: 'Zu dieser Datei sind noch Fragen offen',
      );
  String get continueSetup => text(en: 'Continue', de: 'Weitermachen');
  String get changeChoices => text(en: 'Change settings', de: 'Einstellungen ändern');
  String get undo => text(en: 'Undo import', de: 'Import rückgängig machen');
  String get undoQuestion => text(en: 'Undo this import?', de: 'Diesen Import rückgängig machen?');
  String undoExplanation(String type, ImportRevertCounts? counts) => [
        ..._removed(counts),
        _kept(type),
        text(
          en: 'The rows of the file stay too, so you can import them again.',
          de: 'Auch die Zeilen der Datei bleiben, du kannst sie also noch einmal importieren.',
        ),
      ].join(' ');

  List<String> _removed(ImportRevertCounts? counts) {
    if (counts == null) return const [];
    final (transactions: added, :accounts, :entries) = counts;
    return [
      if (added > 0)
        text(
          en: 'This deletes ${transactions(added)} it added, even if you changed them since.',
          de: 'Gelöscht ${added == 1 ? 'wird' : 'werden'} ${transactions(added)}, die er angelegt '
              'hat, auch wenn du sie seitdem geändert hast.',
        ),
      if (accounts > 0)
        text(
          en: 'This deletes ${accounts == 1 ? '1 account' : '$accounts accounts'} it created, with '
              'all ${entries == 1 ? '1 entry' : '$entries entries'} in there, also those you added '
              'later by hand.',
          de: 'Gelöscht ${accounts == 1 ? 'wird 1 Konto, das' : 'werden $accounts Konten, die'} er '
              'angelegt hat, mit ${entries == 1 ? '1 Eintrag' : 'allen $entries Einträgen'} darin, '
              'auch solchen, die du später von Hand ergänzt hast.',
        ),
    ];
  }

  String _kept(String type) => switch (type) {
        'CategoryImport' => text(
            en: 'All categories stay as they are now, also those it created or changed.',
            de: 'Alle Kategorien bleiben, wie sie jetzt sind, auch die, die er angelegt oder '
                'geändert hat.',
          ),
        'MerchantImport' => text(
            en: 'All merchants stay, also those it created.',
            de: 'Alle Händler bleiben, auch die, die er angelegt hat.',
          ),
        'RuleImport' => text(
            en: 'All rules stay as they are now, also those it created or changed, and so do '
                'categories, tags and merchants.',
            de: 'Alle Regeln bleiben, wie sie jetzt sind, auch die, die er angelegt oder geändert '
                'hat, ebenso Kategorien, Tags und Händler.',
          ),
        'TransactionImport' => text(
            en: 'New categories and tags stay, and so do updates to transactions that were already '
                'there.',
            de: 'Neue Kategorien und Tags bleiben, ebenso Änderungen an Transaktionen, die es schon '
                'gab.',
          ),
        'AccountImport' || 'TradeImport' => text(
            en: 'Your other accounts stay.',
            de: 'Deine anderen Konten bleiben.',
          ),
        _ => text(
            en: 'Everything else it created stays, such as categories, tags, merchants and rules.',
            de: 'Alles andere, was er angelegt hat, bleibt, etwa Kategorien, Tags, Händler und '
                'Regeln.',
          ),
      };
  String get undoUncertain => text(
        en: 'No answer from the server. Look here again in a moment before you try again.',
        de: 'Keine Antwort vom Server. Sieh gleich noch einmal hier nach, bevor du es erneut '
            'versuchst.',
      );
  String get undoingHint => text(
        en: 'Your server is removing what was imported. You can leave this screen.',
        de: 'Dein Server entfernt, was importiert wurde. Du kannst diese Seite verlassen.',
      );
  String get giveUp => text(en: 'Mark as failed', de: 'Als fehlgeschlagen markieren');
  String get giveUpExplanation => text(
        en: 'Nothing has happened for an hour, its job was probably interrupted. Mark it as failed? '
            'You can try again then.',
        de: 'Seit einer Stunde tut sich nichts, sein Job wurde wohl unterbrochen. Als '
            'fehlgeschlagen markieren? Dann kannst du es noch einmal versuchen.',
      );
  String deleteCommittedExplanation(String type, ImportRevertCounts? counts) => [
        text(
          en: 'The import did not finish, but has already saved its data.',
          de: 'Der Import wurde nicht fertig, hat seine Daten aber schon gespeichert.',
        ),
        ..._removed(counts),
        _kept(type),
      ].join(' ');
  String importedRows(String type, int count) => text(
        en: '${rowCount(type, count)} imported',
        de: '${rowCount(type, count)} importiert',
      );
  String get period => text(en: 'Period', de: 'Zeitraum');
  String get income => text(en: 'Income', de: 'Einnahmen');
  String get expenses => text(en: 'Expenses', de: 'Ausgaben');
  String accountName(ImportAccount account) {
    final name = account.name;
    if (account.isHidden) {
      final hidden = text(en: 'An account you cannot see', de: 'Ein Konto, das du nicht siehst');
      return name.isEmpty ? hidden : '$hidden: $name';
    }
    return account.id == null ? '${text(en: 'New account', de: 'Neues Konto')}: $name' : name;
  }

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
  @override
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
        en: 'Nothing was imported. The server says:',
        de: 'Es wurde nichts importiert. Der Server meldet:',
      );
  String failedAfterwards(String type) => switch (type) {
        'CategoryImport' || 'MerchantImport' || 'RuleImport' => text(
            en: 'The import did not finish, but every name in the file exists in Sure. Try again to '
                'finish it, nothing is added twice. The server says:',
            de: 'Der Import wurde nicht fertig, aber alle Namen der Datei gibt es in Sure. Versuch '
                'es noch einmal, um ihn abzuschließen, doppelt angelegt wird dabei nichts. Der '
                'Server meldet:',
          ),
        _ => text(
            en: 'The file was imported, but the import did not finish. Balances may be old. Try '
                'again to finish it, nothing is added twice. The server says:',
            de: 'Die Datei wurde importiert, aber der Import wurde nicht fertig. Salden sind '
                'vielleicht alt. Versuch es noch einmal, um ihn abzuschließen, doppelt angelegt '
                'wird dabei nichts. Der Server meldet:',
          ),
      };

  /// What happens to records whose name is there already.
  String? sameNamesHint(String type) => switch (type) {
        'CategoryImport' => text(
            en: 'A category you already have is changed: it takes over color, icon and parent '
                'category from the file.',
            de: 'Eine Kategorie, die du schon hast, wird geändert: Sie übernimmt Farbe, Symbol und '
                'übergeordnete Kategorie aus der Datei.',
          ),
        'RuleImport' => text(
            en: 'A rule with the same name is overwritten by the one in the file.',
            de: 'Eine Regel mit demselben Namen wird durch die aus der Datei überschrieben.',
          ),
        'MerchantImport' => text(
            en: 'A merchant you already have stays as it is.',
            de: 'Ein Händler, den du schon hast, bleibt, wie er ist.',
          ),
        _ => null,
      };
  String get publishUncertain => text(
        en: 'No answer from the server. Try again, nothing is imported twice.',
        de: 'Keine Antwort vom Server. Versuch es noch einmal, doppelt importiert wird nichts.',
      );

  @override
  String failure(ForkApiException error, {String? fallback}) => switch (error.errorCode) {
        'forbidden' => noRights,
        'unreadable_file' => _unreadable,
        'invalid_file_type' => wrongType,
        'too_many_rows' => _tooManyRows,
        'already_importing' => _alreadyImporting,
        'already_published' => _alreadyPublished,
        'not_publishable' => choicesOpen,
        'unsupported_type' => _onlyWeb,
        'not_revertable' => _notUndoable,
        'not_cancellable' => _stillRunning,
        'not_deletable' => _notDeletable,
        _ => super.failure(error, fallback: fallback),
      };
}
