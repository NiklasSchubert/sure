import '../api/fork_api_client.dart';
import '../recurring_schedule.dart';
import 'feature_strings.dart';

class RecurringStrings extends FeatureStrings {
  const RecurringStrings(super.locale);
  RecurringStrings.of(super.context) : super.of();

  String get title => text(en: 'Recurring', de: 'Wiederkehrend');
  String get moreSubtitle => text(
        en: 'Bills, subscriptions and income on a schedule',
        de: 'Regelmäßige Rechnungen, Abos und Einnahmen',
      );

  String get overdue => text(en: 'Overdue', de: 'Überfällig');
  String get nextSevenDays => text(en: 'Next 7 days', de: 'Nächste 7 Tage');
  String get later => text(en: 'Later', de: 'Später');
  String get dueNext30Days => text(
        en: 'Due in the next 30 days',
        de: 'In den nächsten 30 Tagen fällig',
      );
  String get nothingDue => text(en: 'Nothing due', de: 'Nichts fällig');
  String get noRecurring => text(
        en: 'No active recurring transactions',
        de: 'Keine aktiven wiederkehrenden Transaktionen',
      );
  String get noNextDate => text(en: 'No next date', de: 'Kein nächstes Datum');
  String get autopay => text(en: 'Autopay', de: 'Wird automatisch bezahlt');
  String get pause => text(en: 'Pause', de: 'Pausieren');
  String get resume => text(en: 'Resume', de: 'Fortsetzen');

  String pausedSeries(int count) => text(en: 'Paused ($count)', de: 'Pausiert ($count)');

  String deleteQuestion(String name) => text(en: 'Delete "$name"?', de: '„$name“ löschen?');

  String get offline => text(
        en: 'Offline, showing the last loaded list',
        de: 'Offline, zuletzt geladene Liste',
      );
  String get offlineWithoutList => text(
        en: 'You are offline and no recurring transactions have been loaded yet',
        de: 'Du bist offline und es wurden noch keine wiederkehrenden Transaktionen geladen',
      );
  String get loadFailed => text(
        en: 'Could not load recurring transactions',
        de: 'Wiederkehrende Transaktionen konnten nicht geladen werden',
      );
  String get actionFailed => text(
        en: 'Could not update the recurring transaction',
        de: 'Die wiederkehrende Transaktion konnte nicht aktualisiert werden',
      );

  String get moreActions => text(en: 'More actions', de: 'Weitere Aktionen');
  String get detectPatterns => text(en: 'Identify patterns', de: 'Muster erkennen');
  String detectedPatterns(int count) => text(
        en: count == 1
            ? 'Identified 1 recurring transaction pattern'
            : 'Identified $count recurring transaction patterns',
        de: count == 1
            ? '1 wiederkehrendes Transaktionsmuster erkannt'
            : '$count wiederkehrende Transaktionsmuster erkannt',
      );
  String get suggestionsInBills => text(
        en: 'Confirm new suggestions under More → Bills.',
        de: 'Neue Vorschläge bestätigst du unter Mehr → Rechnungen.',
      );
  String get cleanUp => text(en: 'Pause stale entries', de: 'Alte Einträge pausieren');
  String cleanedUp(int count) => text(
        en: count == 1 ? 'Paused 1 stale entry' : 'Paused $count stale entries',
        de: count == 1 ? '1 alten Eintrag pausiert' : '$count alte Einträge pausiert',
      );
  String get switchOff => text(
        en: 'Disable recurring transactions',
        de: 'Wiederkehrende Transaktionen deaktivieren',
      );
  String get switchOn => text(
        en: 'Enable recurring transactions',
        de: 'Wiederkehrende Transaktionen aktivieren',
      );
  String get switchedOff => text(
        en: 'Recurring transactions are switched off for your family. New ones are not detected.',
        de: 'Wiederkehrende Transaktionen sind für deine Familie deaktiviert. Neue werden nicht erkannt.',
      );
  String get _detectionFailed => text(
        en: 'That did not work, try again later',
        de: 'Das hat nicht geklappt, versuch es später noch einmal',
      );

  /// Of the switch, the detection or the cleanup.
  String detectionFailure(ForkApiException error) {
    if (error.isUnsentWrite) return neverSent;
    if (error.isUnauthorized) return signInAgain;
    return error.message ?? _detectionFailed;
  }

  String get recurringTransaction => text(
        en: 'Recurring transaction',
        de: 'Wiederkehrende Transaktion',
      );
  String get recurringTransactionDescription => text(
        en: 'Track this as a recurring transaction. Amount variance is automatically calculated from past 6 months of similar transactions.',
        de: 'Erfasse das als wiederkehrende Transaktion. Die Schwankungsbreite des Betrags wird automatisch aus ähnlichen Transaktionen der letzten 6 Monate berechnet.',
      );
  String get markAsRecurring => text(en: 'Mark as recurring', de: 'Als wiederkehrend markieren');
  String get markedAsRecurring => text(
        en: 'Marked as recurring',
        de: 'Als wiederkehrend markiert',
      );
  String get alreadyRecurring => text(en: 'Already recurring', de: 'Bereits wiederkehrend');
  String get markUnsupported => text(
        en: 'The server cannot mark transactions as recurring yet',
        de: 'Der Server kann Transaktionen noch nicht als wiederkehrend markieren',
      );
  String get transactionNotFound => text(
        en: 'Transaction not found, pull to refresh',
        de: 'Transaktion nicht gefunden, zum Aktualisieren nach unten ziehen',
      );
  String get markFailed => text(
        en: 'Could not mark as recurring',
        de: 'Konnte nicht als wiederkehrend markiert werden',
      );

  String get add => text(en: 'Add', de: 'Hinzufügen');
  String get edit => text(en: 'Edit', de: 'Bearbeiten');
  String get newBill => text(en: 'New bill', de: 'Neue Rechnung');
  String get newIncome => text(en: 'New income', de: 'Neues Einkommen');
  String get editBill => text(en: 'Edit bill', de: 'Rechnung bearbeiten');
  String get editIncome => text(en: 'Edit income', de: 'Einkommen bearbeiten');

  String name({required bool isIncome}) =>
      isIncome ? text(en: 'Source', de: 'Quelle') : text(en: 'Name', de: 'Name');
  String amount({required bool isIncome}) => isIncome
      ? text(en: 'Amount per paycheck', de: 'Betrag pro Zahltag')
      : text(en: 'Amount', de: 'Betrag');
  String amountEditHint({required bool isIncome}) => isIncome
      ? text(
          en: 'Applies to paydays from now on. Anything already due keeps the amount it was.',
          de: 'Gilt für Zahltage ab jetzt. Bereits Fälliges behält den bisherigen Betrag.',
        )
      : text(
          en: 'Applies to bills due from now on. Anything already due keeps the amount it was.',
          de: 'Gilt für Rechnungen, die ab jetzt fällig werden. Bereits Fälliges behält den bisherigen Betrag.',
        );
  String get currency => text(en: 'Currency', de: 'Währung');
  String firstDueOn({required bool isIncome}) => isIncome
      ? text(en: 'Next payday', de: 'Nächster Zahltag')
      : text(en: 'Next due', de: 'Nächste Fälligkeit');
  String account({required bool isIncome}) => isIncome
      ? text(en: 'Deposits into', de: 'Eingang auf')
      : text(en: 'Paid from', de: 'Bezahlt von');
  String get anyAccount => text(en: 'Any account', de: 'Beliebiges Konto');
  String get kind => text(en: 'Kind', de: 'Art');
  String kindName(String billType) => switch (billType) {
        'subscription' => text(en: 'Subscription', de: 'Abo'),
        'installment' => text(en: 'Installment plan', de: 'Ratenplan'),
        'other' => text(en: 'Other', de: 'Sonstiges'),
        _ => text(en: 'Bill', de: 'Rechnung'),
      };
  String get category => text(en: 'Category', de: 'Kategorie');
  String get installmentCount => text(en: 'Number of payments', de: 'Anzahl der Zahlungen');
  String get installmentCountHint => text(
        en: 'The plan ends after this many payments and shows its progress until then.',
        de: 'Der Plan endet nach so vielen Zahlungen und zeigt bis dahin seinen Fortschritt.',
      );
  String get renewsOn => text(en: 'Renews', de: 'Verlängerung');
  String get trialEndsOn => text(en: 'Trial ends', de: 'Testphase endet');
  String get cancelledOn => text(en: 'Cancelled', de: 'Gekündigt');
  String get cancelledOnHint => text(
        en: 'Recording the date is for your own reference. Pause the bill to stop future ones appearing.',
        de: 'Das Datum dient nur deiner eigenen Übersicht. Pausier die Rechnung, damit keine künftigen mehr erscheinen.',
      );
  String get noDate => text(en: 'Not set', de: 'Nicht festgelegt');
  String get clearDate => text(en: 'Clear date', de: 'Datum entfernen');

  String get moreOptions => text(en: 'More options', de: 'Weitere Optionen');
  String get paymentUrl => text(en: 'Payment link', de: 'Zahlungslink');
  String get paymentUrlHint => text(
        en: 'Where you go to pay this bill.',
        de: 'Wo du diese Rechnung bezahlst.',
      );
  String get bankReference => text(en: 'Bank reference', de: 'Bankreferenz');
  String get bankReferenceHint => text(
        en: 'A stable text from the payment note, like a contract number, with at least 3 characters. Payments on this account that contain it match this bill whatever the amount or date.',
        de: 'Ein gleichbleibender Text aus dem Verwendungszweck, etwa eine Vertragsnummer, mit mindestens 3 Zeichen. Zahlungen auf diesem Konto, die ihn enthalten, werden dieser Rechnung unabhängig von Betrag oder Datum zugeordnet.',
      );
  String get referenceOnly => text(
        en: 'Match by reference only',
        de: 'Nur über die Referenz zuordnen',
      );
  String get referenceOnlyHint => text(
        en: "Ignore the bill's name and the payee. Needs a bank reference.",
        de: 'Name der Rechnung und Zahlungsempfänger werden ignoriert. Benötigt eine Bankreferenz.',
      );
  String get paysAutomatically => text(en: 'Pays automatically', de: 'Wird automatisch bezahlt');
  String get paysAutomaticallyHint => text(
        en: 'Keep it on your bills list, but stop treating it as something to do.',
        de: 'Bleibt in deiner Rechnungsliste, gilt aber nicht mehr als offene Aufgabe.',
      );
  String get notes => text(en: 'Notes', de: 'Notizen');

  String frequency({required bool isIncome}) => isIncome
      ? text(en: "How often you're paid", de: 'Wie oft du bezahlt wirst')
      : text(en: 'How often', de: 'Wie oft');
  String get frequencyNewHint => text(
        en: 'The day details come from the date above. You can refine the schedule after saving.',
        de: 'Die Tagesangaben stammen aus dem Datum oben. Du kannst den Zeitplan nach dem Speichern verfeinern.',
      );
  String get onceHint => text(
        en: 'Only once, on this date. It will not repeat.',
        de: 'Nur einmal, an diesem Datum. Wiederholt sich nicht.',
      );
  String presetName(FrequencyPreset preset) => switch (preset) {
        FrequencyPreset.once => text(en: 'Once', de: 'Einmalig'),
        FrequencyPreset.monthly => text(en: 'Monthly', de: 'Monatlich'),
        FrequencyPreset.weekly => text(en: 'Weekly', de: 'Wöchentlich'),
        FrequencyPreset.biweekly => text(en: 'Every 2 weeks', de: 'Alle 2 Wochen'),
        FrequencyPreset.semimonthly => text(en: 'Twice a month', de: 'Zweimal im Monat'),
        FrequencyPreset.quarterly => text(en: 'Quarterly', de: 'Vierteljährlich'),
        FrequencyPreset.semiannual => text(en: 'Every 6 months', de: 'Alle 6 Monate'),
        FrequencyPreset.annual => text(en: 'Yearly', de: 'Jährlich'),
        FrequencyPreset.interval => text(en: 'Custom interval', de: 'Eigenes Intervall'),
        FrequencyPreset.custom => text(en: 'Custom schedule', de: 'Eigener Zeitplan'),
      };
  String get repeatsEvery => text(en: 'Repeats every', de: 'Wiederholt sich alle');
  String get intervalUnit => text(en: 'Unit', de: 'Einheit');
  String unitName(IntervalUnit unit) => switch (unit) {
        IntervalUnit.weekly => text(en: 'weeks', de: 'Wochen'),
        IntervalUnit.monthly => text(en: 'months', de: 'Monate'),
        IntervalUnit.yearly => text(en: 'years', de: 'Jahre'),
      };
  String get onDay => text(en: 'On day', de: 'Am Tag');
  String get andDay => text(en: 'And day', de: 'Und am Tag');
  String get onWeekday => text(en: 'On', de: 'Am');
  String get inMonth => text(en: 'In', de: 'Im');
  String onceOn({required bool isIncome}) =>
      isIncome ? text(en: 'On', de: 'Am') : text(en: 'Due on', de: 'Fällig am');

  String dayName(int day) {
    if (day == RecurringSchedule.lastDay) return text(en: 'last day', de: 'letzten Tag');
    return text(en: '$day${_englishSuffix(day)}', de: '$day.');
  }

  static String _englishSuffix(int day) {
    final isTeen = day >= 11 && day <= 13;
    if (isTeen) return 'th';
    return switch (day % 10) { 1 => 'st', 2 => 'nd', 3 => 'rd', _ => 'th' };
  }

  /// 0 is Sunday.
  String weekdayName(int weekday) => switch (weekday) {
        0 => text(en: 'Sunday', de: 'Sonntag'),
        1 => text(en: 'Monday', de: 'Montag'),
        2 => text(en: 'Tuesday', de: 'Dienstag'),
        3 => text(en: 'Wednesday', de: 'Mittwoch'),
        4 => text(en: 'Thursday', de: 'Donnerstag'),
        5 => text(en: 'Friday', de: 'Freitag'),
        _ => text(en: 'Saturday', de: 'Samstag'),
      };

  String monthName(int month) => switch (month) {
        1 => text(en: 'January', de: 'Januar'),
        2 => text(en: 'February', de: 'Februar'),
        3 => text(en: 'March', de: 'März'),
        4 => text(en: 'April', de: 'April'),
        5 => text(en: 'May', de: 'Mai'),
        6 => text(en: 'June', de: 'Juni'),
        7 => text(en: 'July', de: 'Juli'),
        8 => text(en: 'August', de: 'August'),
        9 => text(en: 'September', de: 'September'),
        10 => text(en: 'October', de: 'Oktober'),
        11 => text(en: 'November', de: 'November'),
        _ => text(en: 'December', de: 'Dezember'),
      };

  /// For example "Every 2 weeks on Friday".
  String scheduleText(RecurringSchedule schedule) {
    final cadence = schedule.preset == FrequencyPreset.interval
        ? _intervalText(schedule)
        : presetName(schedule.preset);
    final day = schedule.dayOfMonth;
    final secondDay = schedule.secondDayOfMonth;
    final weekday = schedule.weekday;
    final month = schedule.monthOfYear;

    if (schedule.needsWeekday && weekday != null) {
      return text(
        en: '$cadence on ${weekdayName(weekday)}',
        de: '$cadence am ${weekdayName(weekday)}',
      );
    }
    if (schedule.needsMonthOfYear && day != null && month != null) {
      return '$cadence ${_dayInMonth(day, month)}';
    }
    if (schedule.needsSecondDayOfMonth && day != null && secondDay != null) {
      return text(
        en: '$cadence, the ${dayName(day)} and ${dayName(secondDay)}',
        de: '$cadence, am ${dayName(day)} und ${dayName(secondDay)}',
      );
    }
    if (schedule.needsDayOfMonth && day != null) {
      return text(en: '$cadence on the ${dayName(day)}', de: '$cadence am ${dayName(day)}');
    }
    return cadence;
  }

  String _intervalText(RecurringSchedule schedule) {
    final unit = unitName(schedule.intervalUnit ?? IntervalUnit.monthly);
    return text(en: 'Every ${schedule.interval} $unit', de: 'Alle ${schedule.interval} $unit');
  }

  String _dayInMonth(int day, int month) {
    if (day == RecurringSchedule.lastDay) {
      return text(
        en: 'on the last day of ${monthName(month)}',
        de: 'am letzten Tag im ${monthName(month)}',
      );
    }
    return text(
      en: 'on ${monthName(month)} ${dayName(day)}',
      de: 'am ${dayName(day)} ${monthName(month)}',
    );
  }

  String get nameMissing => text(en: 'Enter a name', de: 'Gib einen Namen ein');
  String get amountInvalid => text(
        en: 'Enter an amount greater than 0',
        de: 'Gib einen Betrag über 0 ein',
      );
  String numberBetween(int min, int max) => text(
        en: 'Enter a number from $min to $max',
        de: 'Gib eine Zahl von $min bis $max ein',
      );
  String get checkFields => text(
        en: 'Check the marked fields',
        de: 'Prüf die markierten Felder',
      );

  String get billLoadFailed => text(
        en: 'Could not load this bill',
        de: 'Diese Rechnung konnte nicht geladen werden',
      );
  String get billSaveFailed => text(
        en: 'Could not save, try again later',
        de: 'Konnte nicht gespeichert werden, versuch es später noch einmal',
      );
  String get noConnection => text(
        en: 'No connection to the server',
        de: 'Keine Verbindung zum Server',
      );
  String get billMaybeSaved => text(
        en: 'No answer from the server. Your entries may have been saved. You can save again, that does not create a second one.',
        de: 'Keine Antwort vom Server. Deine Eingaben wurden vielleicht gespeichert. Du kannst noch einmal speichern, dabei entsteht kein zweiter Eintrag.',
      );
  String get billWasSaved => text(
        en: 'Your first attempt was saved, this is it. Change it here if needed.',
        de: 'Dein erster Versuch wurde gespeichert, das ist er. Ändere ihn bei Bedarf hier.',
      );
  String get billNotFound => text(
        en: 'This bill no longer exists',
        de: 'Diese Rechnung gibt es nicht mehr',
      );
  String get billReadOnly => text(
        en: 'You can only view the account of this bill, not change it',
        de: 'Du kannst das Konto dieser Rechnung nur ansehen, nicht ändern',
      );
  String get billsUnsupported => text(
        en: 'The server cannot create or edit bills yet',
        de: 'Der Server kann Rechnungen noch nicht anlegen oder bearbeiten',
      );
  String get previewFeaturesOff => text(
        en: 'Bills are a preview feature. Turn on preview features in the settings under Display and preferences.',
        de: 'Rechnungen sind eine Vorschaufunktion. Schalte Vorschaufunktionen in den Einstellungen unter „Anzeige und Funktionen“ ein.',
      );
  String get recurringSwitchedOff => text(
        en: 'Recurring transactions are switched off for your family',
        de: 'Wiederkehrende Transaktionen sind für deine Familie deaktiviert',
      );
}
