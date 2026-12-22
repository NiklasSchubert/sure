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
  String get loadFailed => text(
        en: 'Could not load recurring transactions',
        de: 'Wiederkehrende Transaktionen konnten nicht geladen werden',
      );
  String get actionFailed => text(
        en: 'Could not update the recurring transaction',
        de: 'Die wiederkehrende Transaktion konnte nicht aktualisiert werden',
      );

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
}
