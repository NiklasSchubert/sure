import '../api/fork_api_client.dart';
import 'transaction_edit_strings.dart';

class TransactionReportingStrings extends TransactionEditStrings {
  const TransactionReportingStrings(super.locale);
  TransactionReportingStrings.of(super.context) : super.of();

  String get exclude => text(en: 'Exclude', de: 'Ausschließen');
  String get excludeDescription => text(
        en: 'Excluded transactions will be removed from budgeting calculations and reports.',
        de: 'Ausgeschlossene Transaktionen werden aus Budgetberechnungen und Berichten entfernt.',
      );

  String oneTime({required bool isIncome}) => isIncome
      ? text(en: 'One-time income', de: 'Einmalige Einnahme')
      : text(en: 'One-time expense', de: 'Einmalige Ausgabe');
  String get oneTimeDescription => text(
        en: "One-time transactions will be excluded from certain budgeting calculations and reports to help you see what's really important.",
        de: 'Einmalige Transaktionen werden aus bestimmten Budgetberechnungen und Berichten ausgeschlossen, damit du das Wichtige besser erkennst.',
      );

  String excludedName(String name) => text(en: '$name, excluded', de: '$name, ausgeschlossen');

  String get oneTimeTransferTitle => text(
        en: 'Mark one side of a transfer?',
        de: 'Eine Seite einer Überweisung markieren?',
      );
  String get oneTimeTransferWarning => text(
        en: 'This is one side of a transfer. If you switch "one-time" off again later, it will count as ordinary spending or income, not as a transfer.',
        de: 'Das ist eine Seite einer Überweisung. Wenn du „einmalig“ später wieder ausschaltest, zählt sie als normale Ausgabe oder Einnahme und nicht mehr als Überweisung.',
      );
  String get markAsOneTime => text(en: 'Mark as one-time', de: 'Als einmalig markieren');

  String get switchUnconfirmed => text(
        en: 'The server did not confirm the change. You can switch it again.',
        de: 'Der Server hat die Änderung nicht bestätigt. Du kannst den Schalter noch einmal betätigen.',
      );
  String get _unsupported => text(
        en: 'The server cannot change this from the app yet',
        de: 'Der Server kann das noch nicht aus der App heraus ändern',
      );
  String get _splitMeanwhile => text(
        en: 'This transaction has been split, so its parts count instead of it',
        de: 'Diese Transaktion wurde aufgeteilt. Statt ihr zählen deshalb ihre Teile',
      );
  String get _partOfSplit => text(
        en: 'A part of a split cannot be marked as one-time',
        de: 'Ein Teil einer Aufteilung lässt sich nicht als einmalig markieren',
      );

  @override
  String failure(ForkApiException error) {
    const missingRecordCodes = {'not_found', 'record_not_found'};
    final isRouteMissing =
        error.statusCode == 404 && !missingRecordCodes.contains(error.errorCode);
    if (isRouteMissing) return _unsupported;

    return switch (error.errorCode) {
      'split_parent' => _splitMeanwhile,
      'split_child' => _partOfSplit,
      _ => super.failure(error),
    };
  }
}
