import '../account_statement.dart';
import '../api/fork_api_client.dart';
import 'import_export_strings.dart';

class AccountStatementStrings extends ImportExportStrings {
  const AccountStatementStrings(super.locale);
  AccountStatementStrings.of(super.context) : super.of();

  @override
  String get title => text(en: 'Statement vault', de: 'Kontoauszug-Tresor');
  String get subtitle => text(
        en: 'Bank statements as PDF, CSV or XLSX',
        de: 'Kontoauszüge als PDF, CSV oder XLSX',
      );
  String get upload => text(en: 'Upload statement', de: 'Kontoauszug hochladen');
  String get archiveHint => text(
        en: 'Statements are only filed here. Their transactions are not imported.',
        de: 'Kontoauszüge werden hier nur abgelegt. Ihre Transaktionen werden nicht importiert.',
      );
  String get unassignedTitle => text(en: 'Not assigned', de: 'Nicht zugeordnet');
  String get linkedTitle => text(en: 'Linked', de: 'Verknüpft');
  String get empty => text(en: 'No statements yet', de: 'Noch keine Kontoauszüge');
  String get notForGuests => text(
        en: 'You do not have the rights for this',
        de: 'Dafür fehlen dir die Rechte',
      );

  String get leaveUnassigned => text(en: 'Leave unassigned', de: 'Nicht zugeordnet lassen');
  String get leaveUnassignedHint => text(
        en: 'Sure suggests an account if it recognizes one',
        de: 'Sure schlägt ein Konto vor, wenn es eines erkennt',
      );
  String get wrongType => text(
        en: 'Choose a PDF, CSV or XLSX file',
        de: 'Wähl eine PDF-, CSV- oder XLSX-Datei',
      );
  String get emptyFile => text(en: 'The file is empty', de: 'Die Datei ist leer');
  String get unreadable => text(
        en: 'The server cannot read this file as a PDF, CSV or XLSX statement',
        de: 'Der Server kann diese Datei nicht als PDF-, CSV- oder XLSX-Auszug lesen',
      );
  String get uploaded => text(en: 'Statement uploaded', de: 'Kontoauszug hochgeladen');
  String get duplicate => text(
        en: 'This file is already in the vault. Nothing was added.',
        de: 'Diese Datei liegt schon im Tresor. Es wurde nichts hinzugefügt.',
      );
  String get hiddenDuplicate => text(
        en: 'This file is already in the vault, linked to an account you cannot see',
        de: 'Diese Datei liegt schon im Tresor, verknüpft mit einem Konto, das du nicht siehst',
      );
  String get uploadUncertain => text(
        en: 'No answer from the server. If the statement is not in the list, upload it again. It '
            'cannot be filed twice.',
        de: 'Keine Antwort vom Server. Wenn der Kontoauszug nicht in der Liste steht, lad ihn noch '
            'einmal hoch. Doppelt abgelegt wird er nicht.',
      );

  String suggestion(String account) => text(en: 'Suggested: $account', de: 'Vorschlag: $account');
  String get noSuggestion => text(en: 'No suggestion', de: 'Kein Vorschlag');
  String get rejected => text(en: 'Suggestion rejected', de: 'Vorschlag abgelehnt');
  String get unknownPeriod => text(en: 'Period unknown', de: 'Zeitraum unbekannt');
  String get openingBalance => text(en: 'Opening balance', de: 'Anfangssaldo');
  String get closingBalance => text(en: 'Closing balance', de: 'Schlusssaldo');

  String get edit => text(en: 'Edit details', de: 'Angaben bearbeiten');
  String get compareBalances => text(en: 'Check balances', de: 'Salden prüfen');
  String get comparisonTitle => text(en: 'Balance check', de: 'Saldenprüfung');
  String checkKind(BalanceCheckKind kind) => switch (kind) {
        BalanceCheckKind.opening => openingBalance,
        BalanceCheckKind.closing => closingBalance,
        BalanceCheckKind.movement => text(en: 'Change in the period', de: 'Bewegung im Zeitraum'),
      };
  String get matched => text(en: 'Matches', de: 'Stimmt überein');
  String get mismatched => text(en: 'Does not match', de: 'Weicht ab');
  String get onStatement => text(en: 'Statement', de: 'Kontoauszug');
  String get inSure => text(en: 'In Sure', de: 'In Sure');
  String get difference => text(en: 'Difference', de: 'Differenz');
  String get nothingToCompare => text(
        en: 'There is nothing to compare yet. The statement needs a period and an opening or closing '
            'balance, and Sure needs balances for these days.',
        de: 'Es gibt noch nichts zu vergleichen. Der Kontoauszug braucht einen Zeitraum und einen '
            'Anfangs- oder Schlusssaldo, und Sure braucht Salden für diese Tage.',
      );

  String linkTo(String account) => text(en: 'Link to $account', de: 'Mit $account verknüpfen');
  String get linkOther => text(en: 'Choose an account to link', de: 'Konto zum Verknüpfen wählen');
  String get reject => text(en: 'Reject suggestion', de: 'Vorschlag ablehnen');
  String get unlink => text(en: 'Unlink', de: 'Verknüpfung aufheben');
  String linked(String account) =>
      text(en: 'Linked to $account', de: 'Mit $account verknüpft');
  String get unlinked => text(en: 'Link removed', de: 'Verknüpfung aufgehoben');
  String get deleted => text(en: 'Statement deleted', de: 'Kontoauszug gelöscht');
  String deleteQuestion(String filename) => text(en: 'Delete "$filename"?', de: '„$filename“ löschen?');
  String get deleteExplanation => text(
        en: 'The file is deleted from your server for good. Transactions and balances stay as they are.',
        de: 'Die Datei wird endgültig von deinem Server gelöscht. Transaktionen und Salden bleiben, '
            'wie sie sind.',
      );
  String get inUse => text(
        en: 'An import uses this statement, so it cannot be deleted',
        de: 'Ein Import verwendet diesen Kontoauszug, deshalb lässt er sich nicht löschen',
      );

  @override
  String failure(ForkApiException error, {String? fallback}) => switch (error.errorCode) {
        'forbidden' => notForGuests,
        'in_use' => inUse,
        'duplicate' => hiddenDuplicate,
        _ => super.failure(error, fallback: fallback),
      };
}
