import 'feature_strings.dart';

class TransferStrings extends FeatureStrings {
  const TransferStrings(super.locale);
  TransferStrings.of(super.context) : super.of();

  String get hintDescription => text(
        en: 'This looks like money moved between your own accounts. Match it so it stops counting as income or spending.',
        de: 'Das sieht nach Geld aus, das du zwischen deinen eigenen Konten verschoben hast. Ordne es zu, damit es nicht mehr als Einnahme oder Ausgabe zählt.',
      );
  String get matchDescription => text(
        en: 'Moved money between your own accounts? Match this with its other side so it stops counting as income or spending.',
        de: 'Hast du Geld zwischen deinen eigenen Konten verschoben? Ordne die Gegenseite zu, damit es nicht mehr als Einnahme oder Ausgabe zählt.',
      );
  String get autoMatchedTransfer => text(
        en: 'Auto-matched transfer',
        de: 'Automatisch zugeordnete Überweisung',
      );
  String get matchTransfer => text(en: 'Match transfer', de: 'Überweisung zuordnen');
  String get notATransfer => text(en: 'Not a transfer', de: 'Keine Überweisung');
  String get confirm => text(en: 'Confirm', de: 'Bestätigen');
  String get reject => text(en: 'Reject', de: 'Ablehnen');

  String get matchingTransactions => text(
        en: 'Matching transactions',
        de: 'Passende Transaktionen',
      );
  String get noMatchingTransactions => text(
        en: 'No matching transactions in your other accounts',
        de: 'Keine passenden Transaktionen in deinen anderen Konten',
      );
  String get bookOtherSideIn => text(
        en: 'Or book the other side in',
        de: 'Oder buche die Gegenseite auf',
      );
  String get rejectedBefore => text(en: 'rejected before', de: 'schon einmal abgelehnt');

  String get matchQuestion => text(
        en: 'Match these as a transfer?',
        de: 'Als Überweisung zuordnen?',
      );
  String get matchExplanation => text(
        en: 'Both transactions stay and are linked as one transfer.',
        de: 'Beide Transaktionen bleiben erhalten und werden zu einer Überweisung verknüpft.',
      );
  String get bookQuestion => text(en: 'Book the other side?', de: 'Gegenseite buchen?');
  String get book => text(en: 'Book', de: 'Buchen');
  String bookExplanation(String accountName) => text(
        en: 'This creates a new transaction in $accountName, changes the balance there and links both as one transfer.',
        de: 'Damit entsteht eine neue Transaktion auf $accountName. Der Kontostand dort ändert sich, und beide werden zu einer Überweisung verknüpft.',
      );
  String bookedInCurrency(String currency, String accountCurrency) => text(
        en: 'It is booked in $currency and converted to $accountCurrency for the balance.',
        de: 'Sie wird in $currency gebucht und für den Kontostand in $accountCurrency umgerechnet.',
      );
  String get thisAccount => text(en: 'this account', de: 'dieses Konto');

  String get matched => text(en: 'Matched as transfer', de: 'Als Überweisung zugeordnet');
  String get confirmed => text(en: 'Transfer confirmed', de: 'Überweisung bestätigt');
  String get rejected => text(en: 'Match rejected', de: 'Zuordnung abgelehnt');
  String get hintDismissed => text(
        en: "Won't suggest this again",
        de: 'Wird nicht mehr vorgeschlagen',
      );
  String get actionFailed => text(
        en: 'Could not update the transfer',
        de: 'Die Überweisung konnte nicht aktualisiert werden',
      );
  String get matchOptionsFailed => text(
        en: 'Could not load matching transactions',
        de: 'Passende Transaktionen konnten nicht geladen werden',
      );

  String autoMatchedWith(String? accountName) {
    final account = accountName ?? text(en: 'another account', de: 'einem anderen Konto');
    return text(
      en: 'Sure matched this with a transaction in $account. Confirm it to count it as a transfer.',
      de: 'Sure hat das einer Transaktion in $account zugeordnet. Bestätige es, damit es als Überweisung zählt.',
    );
  }

  String daysApart(int days) {
    if (days == 0) return text(en: 'same day', de: 'am selben Tag');
    return text(
      en: days == 1 ? '1 day apart' : '$days days apart',
      de: days == 1 ? '1 Tag auseinander' : '$days Tage auseinander',
    );
  }

  String get newTransfer => text(en: 'New transfer', de: 'Neue Überweisung');
  String get transferInstead => text(
        en: 'Transfer between accounts',
        de: 'Zwischen Konten überweisen',
      );
  String get from => text(en: 'From', de: 'Von');
  String get to => text(en: 'To', de: 'An');
  String get swapAccounts => text(en: 'Swap accounts', de: 'Konten tauschen');
  String get chooseAccount => text(en: 'Choose an account', de: 'Wähle ein Konto');
  String get needsTwoAccounts => text(
        en: 'You need at least two accounts for a transfer.',
        de: 'Für eine Überweisung brauchst du mindestens zwei Konten.',
      );
  String get amount => text(en: 'Amount', de: 'Betrag');
  String get receivedAmount => text(en: 'Amount received', de: 'Betrag beim Empfänger');
  String get date => text(en: 'Date', de: 'Datum');
  String get notes => text(en: 'Notes', de: 'Notizen');
  String get bankCharges => text(en: 'Bank charges', de: 'Bankgebühren');
  String get outgoingFee => text(en: 'Outgoing fee', de: 'Gebühr für den Ausgang');
  String get incomingFee => text(en: 'Incoming fee', de: 'Gebühr für den Eingang');
  String get outgoingFeeHint => text(
        en: 'Charged on top of the amount',
        de: 'Wird zusätzlich zum Betrag abgebucht',
      );
  String get incomingFeeHint => text(
        en: 'Taken off what arrives',
        de: 'Geht von dem ab, was ankommt',
      );

  String get rateLoading => text(en: 'Looking up the rate …', de: 'Wechselkurs wird gesucht …');
  String get rateOfTheDay => text(
        en: "Leave empty to use the day's exchange rate",
        de: 'Lass das Feld leer, um den Wechselkurs des Tages zu nehmen',
      );
  String rateKnown(String equation, String? converted) {
    final outcome = converted == null ? '' : ' ≈ $converted';
    return text(
      en: "Leave empty to use the day's exchange rate: $equation$outcome",
      de: 'Lass das Feld leer, um den Wechselkurs des Tages zu nehmen: $equation$outcome',
    );
  }

  String get rateMissing => text(
        en: 'There is no exchange rate for this day. Enter what arrives.',
        de: 'Für diesen Tag gibt es keinen Wechselkurs. Gib ein, was ankommt.',
      );

  String get plainTransferHint => text(
        en: 'Counts neither as income nor as spending.',
        de: 'Zählt weder als Einnahme noch als Ausgabe.',
      );
  String get loanPaymentHint => text(
        en: 'This is a loan payment. Budgets and reports count it as spending.',
        de: 'Das ist eine Kreditrate. Budgets und Berichte zählen sie als Ausgabe.',
      );
  String get cardPaymentHint => text(
        en: "This pays off what you owe there. It doesn't count as spending, as the purchases already do.",
        de: 'Damit begleichst du, was du dort schuldest. Das zählt nicht als Ausgabe, denn das tun schon die Einkäufe.',
      );
  String get investmentHint => text(
        en: 'This is an investment contribution. Budgets count it as spending, unless you turned that off in the settings.',
        de: 'Das ist ein Anlagebeitrag. Budgets zählen ihn als Ausgabe, außer du hast das in den Einstellungen ausgeschaltet.',
      );

  String get checkFields => text(
        en: 'Check the marked fields',
        de: 'Prüfe die markierten Felder',
      );
  String get accountMissing => text(en: 'Choose an account', de: 'Wähle ein Konto');
  String amountInvalid(int decimals) {
    if (decimals == 0) {
      return text(
        en: 'Enter an amount above zero, without decimals',
        de: 'Gib einen Betrag über null ein, ohne Nachkommastellen',
      );
    }
    return text(
      en: 'Enter an amount above zero, with at most $decimals decimals',
      de: 'Gib einen Betrag über null ein, mit höchstens $decimals Nachkommastellen',
    );
  }

  String get offlineCreate => text(
        en: 'You are offline. A transfer needs a connection, so it is not saved for later.',
        de: 'Du bist offline. Eine Überweisung braucht eine Verbindung und wird nicht für später gespeichert.',
      );
  String get offline => text(
        en: 'No connection to the server',
        de: 'Keine Verbindung zum Server',
      );
  String get unsupported => text(
        en: "Your server can't do this yet. Update it first.",
        de: 'Dein Server kann das noch nicht. Aktualisiere ihn zuerst.',
      );
  String get accountGone => text(
        en: 'One of the accounts no longer exists or is disabled',
        de: 'Eines der Konten gibt es nicht mehr oder es ist deaktiviert',
      );
  String get created => text(en: 'Transfer created', de: 'Überweisung erstellt');
  String get createFailed => text(
        en: 'Could not create the transfer',
        de: 'Die Überweisung konnte nicht erstellt werden',
      );
  String get maybeCreated => text(
        en: "No answer from the server, so the transfer may be saved already. Tap Save again to make sure. It won't be booked twice.",
        de: 'Keine Antwort vom Server, die Überweisung ist vielleicht schon gespeichert. Tippe noch einmal auf Speichern, um sicherzugehen. Sie wird nicht doppelt gebucht.',
      );
  String get createdEarlier => text(
        en: 'The transfer was saved before and has been changed since',
        de: 'Die Überweisung war schon gespeichert und wurde seitdem geändert',
      );

  @override
  String get discardQuestion => text(en: 'Discard this transfer?', de: 'Überweisung verwerfen?');
  String get leaveUnconfirmedQuestion => text(
        en: 'Leave without an answer?',
        de: 'Ohne Antwort verlassen?',
      );
  String get leaveUnconfirmed => text(
        en: 'The transfer may be saved already. You can find out the next time you open this form.',
        de: 'Die Überweisung ist vielleicht schon gespeichert. Wenn du dieses Formular das nächste Mal öffnest, kannst du es herausfinden.',
      );
  String get unfinished => text(
        en: "The server never answered this transfer, so it may be saved already. Tap Save to make sure. It won't be booked twice.",
        de: 'Zu dieser Überweisung kam keine Antwort vom Server, sie ist vielleicht schon gespeichert. Tippe auf Speichern, um sicherzugehen. Sie wird nicht doppelt gebucht.',
      );
  String get discardUnfinished => text(
        en: 'Discard and start over',
        de: 'Verwerfen und neu anfangen',
      );
  String get discardUnfinishedWarning => text(
        en: 'The transfer may be saved already. Look for it in the list first: if you enter it again, it is booked twice.',
        de: 'Die Überweisung ist vielleicht schon gespeichert. Schau zuerst in der Liste nach: Wenn du sie noch einmal eingibst, wird sie doppelt gebucht.',
      );
  String get leave => text(en: 'Leave', de: 'Verlassen');

  String get balancesRecalculating => text(
        en: 'Balances are being recalculated …',
        de: 'Kontostände werden neu berechnet …',
      );
  String get balancesOverdue => text(
        en: 'Some balances may be out of date',
        de: 'Manche Kontostände sind vielleicht nicht aktuell',
      );
  String get recalculate => text(en: 'Recalculate', de: 'Neu berechnen');
  String get recalculateFailed => text(
        en: 'The balances could not be recalculated. Try again later.',
        de: 'Die Kontostände konnten nicht neu berechnet werden. Versuch es später noch einmal.',
      );

  String get edit => text(en: 'Edit', de: 'Bearbeiten');
  String get editTransfer => text(en: 'Edit transfer', de: 'Überweisung bearbeiten');
  String get category => text(en: 'Category', de: 'Kategorie');
  String get investmentContribution => text(
        en: 'Investment contribution',
        de: 'Einzahlung als Investition',
      );
  String get investmentContributionHint => text(
        en: 'Count this transfer as spending in budgets and reports',
        de: 'Diese Überweisung in Budgets und Berichten als Ausgabe zählen',
      );
  String get updated => text(en: 'Transfer updated', de: 'Überweisung aktualisiert');
  String get maybeUpdated => text(
        en: 'No answer from the server, so the changes may be saved already. You can safely save again.',
        de: 'Keine Antwort vom Server, die Änderungen sind vielleicht schon gespeichert. Du kannst gefahrlos noch einmal speichern.',
      );
  String get detailsFailed => text(
        en: 'Could not load the transfer',
        de: 'Die Überweisung konnte nicht geladen werden',
      );
  String get readOnly => text(
        en: 'You need write access to both accounts to edit this transfer.',
        de: 'Du brauchst Schreibzugriff auf beide Konten, um diese Überweisung zu bearbeiten.',
      );
  String get hiddenSide => text(
        en: 'In an account that is not shared with you',
        de: 'In einem Konto, das nicht mit dir geteilt ist',
      );
  String get fee => text(en: 'Fee', de: 'Gebühr');

  String get remove => text(en: 'Remove transfer', de: 'Überweisung entfernen');
  String get removeQuestion => text(en: 'Remove transfer?', de: 'Überweisung entfernen?');
  String get bothStay => text(
        en: 'Both transactions stay and count as income and spending again:',
        de: 'Beide Transaktionen bleiben erhalten und zählen wieder als Einnahme und Ausgabe:',
      );
  String get feesAreDeleted => text(
        en: 'These fees are deleted:',
        de: 'Diese Gebühren werden gelöscht:',
      );
  String get notesAreDeleted => text(
        en: "The transfer's notes are deleted:",
        de: 'Die Notizen der Überweisung werden gelöscht:',
      );
  String get removed => text(en: 'Transfer removed', de: 'Überweisung entfernt');
  String get removeFailed => text(
        en: 'Could not remove the transfer',
        de: 'Die Überweisung konnte nicht entfernt werden',
      );
  String get maybeRemoved => text(
        en: 'No answer from the server, so the transfer may be removed already. Check again once you are online.',
        de: 'Keine Antwort vom Server, die Überweisung ist vielleicht schon entfernt. Prüf es noch einmal, wenn du online bist.',
      );
  String get alreadyGone => text(
        en: 'This transfer no longer exists',
        de: 'Diese Überweisung gibt es nicht mehr',
      );
}
