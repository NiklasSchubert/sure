import 'feature_strings.dart';

class BillsStrings extends FeatureStrings {
  const BillsStrings(super.locale);
  BillsStrings.of(super.context) : super.of();

  String get title => text(en: 'Bills', de: 'Rechnungen');
  String get moreSubtitle => text(
        en: 'What is due, overdue and paid this month',
        de: 'Was diesen Monat fällig, überfällig und bezahlt ist',
      );

  String get overdue => text(en: 'Overdue', de: 'Überfällig');
  String get thisMonth => text(en: 'This month', de: 'Diesen Monat');
  String get later => text(en: 'Later', de: 'Nach diesem Monat');
  String get paidThisMonth => text(en: 'Paid this month', de: 'Diesen Monat bezahlt');
  String skippedBills(int count) => text(en: 'Skipped ($count)', de: 'Übersprungen ($count)');
  String pausedBills(int count) => text(en: 'Paused ($count)', de: 'Pausiert ($count)');

  String get leftThisMonth => text(en: 'Left to pay this month', de: 'Diesen Monat noch zu zahlen');
  String get nothingLeft => text(en: 'Nothing left to pay', de: 'Nichts mehr zu zahlen');
  String get noBills => text(en: 'No bills yet', de: 'Noch keine Rechnungen');
  String get noBillsDescription => text(
        en: 'Recurring expenses show up here once they are due',
        de: 'Wiederkehrende Ausgaben erscheinen hier, sobald sie anstehen',
      );

  String get dueToday => text(en: 'Due today', de: 'Heute fällig');
  String dueOn(String date) => text(en: 'Due $date', de: 'Fällig am $date');
  String wasDueOn(String date) => text(en: 'Was due $date', de: 'War am $date fällig');
  String snoozedUntil(String date) => text(en: 'Snoozed until $date', de: 'Verschoben bis $date');
  String overdueSince(int days, String date) => text(
        en: '${days == 1 ? '1 day' : '$days days'} overdue · due $date',
        de: 'Seit ${days == 1 ? '1 Tag' : '$days Tagen'} überfällig · fällig am $date',
      );

  String remaining(String amount) => text(en: '$amount remaining', de: '$amount ausstehend');
  String paidHeadline(String amount) => text(en: '$amount paid', de: '$amount bezahlt');
  String paidOf(String paid, String expected) => text(
        en: '$paid of $expected paid',
        de: '$paid von $expected bezahlt',
      );
  String get skipped => text(en: 'Skipped', de: 'Übersprungen');
  String get paused => text(en: 'Paused', de: 'Pausiert');

  String get dueDate => text(en: 'Due date', de: 'Fälligkeitsdatum');
  String get account => text(en: 'Account', de: 'Konto');
  String get merchant => text(en: 'Merchant', de: 'Händler');
  String get autopay => text(en: 'Pays automatically', de: 'Wird automatisch bezahlt');
  String get readOnly => text(
        en: 'The account is shared with you read-only',
        de: 'Das Konto ist nur zum Ansehen mit dir geteilt',
      );

  String get pay => text(en: 'Pay', de: 'Bezahlen');
  String get markPaid => text(en: 'Mark paid', de: 'Als bezahlt markieren');
  String get markPaidHint => text(
        en: 'Settles the rest without recording a transaction.',
        de: 'Markiert den Restbetrag als bezahlt, ohne eine Transaktion zu erfassen.',
      );
  String get skip => text(en: 'Skip', de: 'Überspringen');
  String get snooze => text(en: 'Snooze', de: 'Verschieben');
  String get changeAmount => text(en: 'Change amount', de: 'Betrag ändern');
  String get changeAmountHint => text(
        en: 'Applies to this due date only',
        de: 'Gilt nur für diese Fälligkeit',
      );
  String get reopen => text(en: 'Reopen', de: 'Wieder öffnen');
  String get amount => text(en: 'Amount', de: 'Betrag');
  String get amountNotValid => text(
        en: 'Enter an amount of 0 or more',
        de: 'Gib einen Betrag von mindestens 0 ein',
      );

  String get markedPaid => text(en: 'Bill marked paid', de: 'Rechnung als bezahlt markiert');
  String get billSkipped => text(en: 'Bill skipped', de: 'Rechnung übersprungen');
  String get reopened => text(en: 'Bill reopened', de: 'Rechnung wieder geöffnet');
  String get reopenedStillPaid => text(
        en: 'Bill reopened. Its payment is still recorded.',
        de: 'Rechnung wieder geöffnet. Die Zahlung bleibt erfasst.',
      );
  String get amountChanged => text(
        en: 'Expected amount updated',
        de: 'Erwarteter Betrag aktualisiert',
      );

  String get offline => text(
        en: 'Offline, showing the last loaded list',
        de: 'Offline, zuletzt geladene Liste',
      );
  String get offlineWithoutList => text(
        en: 'You are offline and no bills have been loaded yet',
        de: 'Du bist offline und es wurden noch keine Rechnungen geladen',
      );
  String get loadFailed => text(
        en: 'Could not load bills',
        de: 'Rechnungen konnten nicht geladen werden',
      );
  String get actionFailed => text(
        en: 'Could not update the bill',
        de: 'Die Rechnung konnte nicht aktualisiert werden',
      );
  String get billChangedElsewhere => text(
        en: 'The bill has changed in the meantime, the list was reloaded',
        de: 'Die Rechnung hat sich inzwischen geändert, die Liste wurde neu geladen',
      );
  String get openLinkFailed => text(
        en: 'Could not open the payment page',
        de: 'Die Zahlungsseite konnte nicht geöffnet werden',
      );

  String get previewFeaturesOff => text(
        en: 'Bills are a preview feature. Turn on preview features in the settings under Display and preferences.',
        de: 'Rechnungen sind eine Vorschau. Schalte Vorschaufunktionen in den Einstellungen unter „Anzeige und Funktionen“ ein.',
      );
  String get recurringOff => text(
        en: 'Recurring transactions are switched off for your family. Switch them on under More → Recurring to see bills.',
        de: 'Wiederkehrende Transaktionen sind für deine Familie ausgeschaltet. Aktiviere sie unter Mehr → Wiederkehrend, um Rechnungen zu sehen.',
      );
  String get unsupportedByServer => text(
        en: 'The server does not offer bills to the app yet. Update it to see them here.',
        de: 'Der Server stellt der App noch keine Rechnungen bereit. Aktualisiere ihn, um sie hier zu sehen.',
      );

  String get payments => text(en: 'Payments', de: 'Zahlungen');
  String get manualPayment => text(en: 'Manual payment', de: 'Manuelle Zahlung');
  String get hiddenTransaction => text(en: 'A transaction', de: 'Eine Transaktion');
  String get linkTransaction => text(en: 'Link a transaction', de: 'Transaktion verknüpfen');
  String get recordPayment => text(en: 'Record payment', de: 'Zahlung erfassen');
  String get recordPaymentHint => text(
        en: 'For a payment that has no transaction here',
        de: 'Für eine Zahlung, zu der es hier keine Transaktion gibt',
      );
  String get date => text(en: 'Date', de: 'Datum');
  String get amountNotAboveZero => text(
        en: 'Enter an amount above 0',
        de: 'Gib einen Betrag über 0 ein',
      );
  String get unlink => text(en: 'Unlink', de: 'Verknüpfung aufheben');
  String get unlinkQuestion => text(en: 'Unlink this payment?', de: 'Zahlungszuordnung aufheben?');
  String get unlinkHint => text(
        en: 'The transaction stays, it just no longer pays this bill.',
        de: 'Die Transaktion bleibt erhalten, sie bezahlt nur diese Rechnung nicht mehr.',
      );
  String get deletePaymentQuestion => text(en: 'Delete this payment?', de: 'Diese Zahlung löschen?');
  String get deletePaymentHint => text(
        en: 'It has no transaction, so nothing of it remains.',
        de: 'Sie hat keine Transaktion, es bleibt also nichts von ihr übrig.',
      );

  String get needsReview => text(en: 'Needs review', de: 'Zu prüfen');
  String isPaymentFor(String bill) => text(
        en: 'Is this the payment for $bill?',
        de: 'Ist das die Zahlung für $bill?',
      );
  String get linkPayment => text(en: 'Link payment', de: 'Zahlung verknüpfen');
  String get notThisOne => text(en: 'Not this one', de: 'Nicht diese Transaktion');

  String get sameMerchant => text(en: 'Same merchant', de: 'Gleicher Händler');
  String get nameMatches => text(en: 'Name matches', de: 'Name passt');
  String get sameTransfer => text(
        en: 'Transfer to the same account',
        de: 'Überweisung auf dasselbe Konto',
      );
  String get referenceMatches => text(
        en: 'Bank reference in the note',
        de: 'Verwendungszweck passt',
      );
  String get exactAmount => text(en: 'Exact amount', de: 'Exakter Betrag');
  String amountOff(String amount) => text(en: '$amount off', de: '$amount Abweichung');
  String get dueDateMatches => text(en: 'Due-date match', de: 'Fälligkeitsdatum passt');
  String daysBeforeDue(int days) => text(
        en: '${days == 1 ? '1 day' : '$days days'} before due',
        de: '${days == 1 ? '1 Tag' : '$days Tage'} vor Fälligkeit',
      );
  String daysAfterDue(int days) => text(
        en: '${days == 1 ? '1 day' : '$days days'} after due',
        de: '${days == 1 ? '1 Tag' : '$days Tage'} nach Fälligkeit',
      );

  String whichPaid(String bill) => text(
        en: 'Which transaction paid $bill?',
        de: 'Welche Transaktion hat $bill bezahlt?',
      );
  String get searchTransactions => text(en: 'Search transactions', de: 'Transaktionen suchen');
  String get likelyPayments => text(en: 'Likely matches', de: 'Mögliche Treffer');
  String get nearbyTransactions => text(
        en: 'Other transactions around the due date',
        de: 'Weitere Transaktionen um die Fälligkeit',
      );
  String get noCandidates => text(
        en: 'No nearby transactions to link. Search to look further back.',
        de: 'Keine passenden Transaktionen in zeitlicher Nähe gefunden. Suche, um weiter zurückzugehen.',
      );
  String noSearchResults(String query) => text(
        en: 'Nothing matching $query.',
        de: 'Keine Treffer für „$query“.',
      );
  String get candidatesFailed => text(
        en: 'Could not load transactions',
        de: 'Transaktionen konnten nicht geladen werden',
      );
  String amountLeft(String amount) => text(en: '$amount left', de: 'noch $amount übrig');
  String get usedUp => text(en: 'Already used', de: 'Bereits verwendet');

  String get paymentLinked => text(en: 'Payment applied', de: 'Zahlung zugeordnet');
  String get paymentRecorded => text(en: 'Payment recorded', de: 'Zahlung erfasst');
  String get paymentUnlinked => text(en: 'Payment unlinked', de: 'Zahlungszuordnung entfernt');
  String get paymentDeleted => text(en: 'Payment deleted', de: 'Zahlung gelöscht');
  String staysPaid(String done) => text(
        en: '$done. The bill stays marked as paid.',
        de: '$done. Die Rechnung bleibt als bezahlt markiert.',
      );
  String staysSkipped(String done) => text(
        en: '$done. The bill stays skipped.',
        de: '$done. Die Rechnung bleibt übersprungen.',
      );
  String get matchRejected => text(
        en: "Dismissed. That transaction won't be suggested for this bill again.",
        de: 'Vorschlag abgelehnt. Diese Transaktion wird für diese Rechnung nicht mehr vorgeschlagen.',
      );

  /// Null for a [code] that is not about a payment.
  String? paymentRefusal(String? code) => switch (code) {
        'already_allocated' => text(
            en: 'That transaction is already applied to this bill',
            de: 'Diese Transaktion ist dieser Rechnung bereits zugeordnet',
          ),
        'entry_exhausted' => text(
            en: "That transaction's full amount is already applied to other payments due",
            de: 'Der volle Betrag dieser Transaktion ist schon anderen fälligen Zahlungen zugeordnet',
          ),
        'split_counterpart_allocated' => text(
            en: 'That transaction is split, and the original charge or one of its parts is already applied to a bill',
            de: 'Diese Transaktion ist aufgeteilt, und die ursprüngliche Buchung oder einer ihrer Teile ist schon einer Rechnung zugeordnet',
          ),
        'over_allocation' => text(
            en: "That would allocate more than the transaction's amount",
            de: 'Damit würdest du mehr als den Transaktionsbetrag zuordnen.',
          ),
        'missing_rate' => text(
            en: 'There is no exchange rate for this transaction',
            de: 'Für diese Transaktion gibt es keinen Wechselkurs',
          ),
        'transaction_not_found' => text(
            en: 'That transaction no longer exists',
            de: 'Diese Transaktion gibt es nicht mehr',
          ),
        _ => null,
      };

  String possibleBills(int count) => text(
        en: 'Possible new bills ($count)',
        de: 'Mögliche neue Rechnungen ($count)',
      );
  String possibleIncome(int count) => text(
        en: 'Possible new income ($count)',
        de: 'Mögliches neues Einkommen ($count)',
      );
  String seenTimes(int count) => text(
        en: count == 1 ? 'seen once' : 'seen $count times',
        de: count == 1 ? 'einmal gesehen' : '$count-mal gesehen',
      );
  String nextOn(String date) => text(en: 'next $date', de: 'nächste am $date');
  String get addBill => text(en: 'Add bill', de: 'Rechnung hinzufügen');
  String get addIncome => text(en: 'Add income', de: 'Einkommen hinzufügen');
  String get notABill => text(en: 'Not a bill', de: 'Keine Rechnung');
  String get notIncome => text(en: 'Not income', de: 'Kein Einkommen');
  String dismissQuestion(String name) => text(
        en: 'Dismiss $name?',
        de: '$name verwerfen?',
      );
  String get dismissHint => text(
        en: "This pattern won't be suggested again.",
        de: 'Dieses Muster wird nicht mehr vorgeschlagen.',
      );
  String get billAdded => text(
        en: 'Bill added to your recurring transactions',
        de: 'Rechnung zu deinen wiederkehrenden Transaktionen hinzugefügt',
      );
  String get incomeAdded => text(
        en: 'Income added. You find it under Recurring.',
        de: 'Einkommen hinzugefügt. Du findest es unter „Wiederkehrend“.',
      );
  String get suggestionDismissed => text(
        en: "Dismissed. This pattern won't be suggested again.",
        de: 'Verworfen. Dieses Muster wird nicht mehr vorgeschlagen.',
      );
  String get suggestionsFailed => text(
        en: 'Could not load suggested bills',
        de: 'Vorgeschlagene Rechnungen konnten nicht geladen werden',
      );

  String get answerLost => text(
        en: 'No clear answer from the server. The list was reloaded, check it before you try again.',
        de: 'Keine eindeutige Antwort vom Server. Die Liste wurde neu geladen, prüfe sie, bevor du es noch einmal versuchst.',
      );
  String get outcomeUnknown => text(
        en: 'No clear answer from the server. The change may have been made. Reload before you try again.',
        de: 'Keine eindeutige Antwort vom Server. Die Änderung wurde vielleicht gespeichert. Lade neu, bevor du es noch einmal versuchst.',
      );
  String get outdated => text(
        en: 'This list may be outdated. Pull down to reload it before you change anything.',
        de: 'Diese Liste ist vielleicht veraltet. Zieh sie nach unten, um sie neu zu laden, bevor du etwas änderst.',
      );
  String get actionUnsupported => text(
        en: 'The server does not support this yet. Update it first.',
        de: 'Der Server unterstützt das noch nicht. Aktualisiere ihn zuerst.',
      );
}
