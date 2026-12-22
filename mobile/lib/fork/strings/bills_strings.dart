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
        en: 'Bill reopened. Its payment is still recorded, you can unlink it on the web.',
        de: 'Rechnung wieder geöffnet. Die Zahlung bleibt erfasst, du kannst die Verknüpfung im Web aufheben.',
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
        en: 'Bills are a preview feature. Turn on preview features on the web under Settings → Preferences.',
        de: 'Rechnungen sind eine Vorschau. Schalte Vorschaufunktionen im Web unter Einstellungen → Einstellungen frei.',
      );
  String get recurringOff => text(
        en: 'Recurring transactions are switched off for your family. Switch them on in the web app to see bills.',
        de: 'Wiederkehrende Transaktionen sind für deine Familie ausgeschaltet. Aktiviere sie im Web, um Rechnungen zu sehen.',
      );
  String get unsupportedByServer => text(
        en: 'The server does not offer bills to the app yet. Update it to see them here.',
        de: 'Der Server stellt der App noch keine Rechnungen bereit. Aktualisiere ihn, um sie hier zu sehen.',
      );
}
