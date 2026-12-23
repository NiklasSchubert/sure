import 'feature_strings.dart';

class PendingDuplicateStrings extends FeatureStrings {
  const PendingDuplicateStrings(super.locale);
  PendingDuplicateStrings.of(super.context) : super.of();

  String get suggestionTitle => text(
        en: 'Possible duplicate detected',
        de: 'Mögliches Duplikat erkannt',
      );
  String get suggestionDescription => text(
        en: 'This pending transaction may be the same as the booked one below. If so, merge them so nothing counts twice.',
        de: 'Diese ausstehende Transaktion ist womöglich dieselbe wie die gebuchte darunter. Führ sie in dem Fall zusammen, damit nichts doppelt zählt.',
      );
  String get mergerTitle => text(en: 'Already booked?', de: 'Schon gebucht?');
  String get mergerDescription => text(
        en: 'If the bank has booked this pending transaction as a second one, merge the two.',
        de: 'Wenn die Bank diese ausstehende Transaktion als zweite gebucht hat, führ beide zusammen.',
      );

  String get merge => text(en: 'Merge', de: 'Zusammenführen');
  String get notTheSame => text(en: 'Not the same', de: 'Nicht dieselbe');
  String get findBooking => text(en: 'Find the booking', de: 'Buchung suchen');
  String get tryAgain => text(en: 'Try again', de: 'Erneut versuchen');
  String get loadMore => text(en: 'Show more', de: 'Mehr anzeigen');

  String get chooseBooking => text(
        en: 'Which transaction is the booking?',
        de: 'Welche Transaktion ist die Buchung?',
      );
  String get noBookings => text(
        en: 'No booked transactions found in this account',
        de: 'Keine gebuchten Transaktionen in diesem Konto gefunden',
      );
  String get readOnly => text(
        en: "You can't merge transactions in this account",
        de: 'Du kannst in diesem Konto keine Transaktionen zusammenführen',
      );

  String get confirmTitle => text(
        en: 'Merge the transactions?',
        de: 'Transaktionen zusammenführen?',
      );
  String get stays => text(en: 'Stays', de: 'Bleibt');
  String get isDeleted => text(en: 'Is deleted', de: 'Wird gelöscht');
  String get whatCarriesOver => text(
        en: 'The booking keeps its name and amount and takes over notes, tags and attachments. It also takes over date and category, unless you have edited it yourself. This cannot be undone.',
        de: 'Die Buchung behält Namen und Betrag und übernimmt Notizen, Tags und Anhänge. Auch Datum und Kategorie übernimmt sie, außer du hast sie selbst bearbeitet. Das lässt sich nicht rückgängig machen.',
      );

  String get amountsDiffer => text(
        en: 'The two amounts differ clearly. Check that this is the right booking.',
        de: 'Die beiden Beträge weichen deutlich voneinander ab. Prüf, ob das die richtige Buchung ist.',
      );
  String get oppositeSigns => text(
        en: 'One of the two is income, the other an expense. Check that this is the right booking.',
        de: 'Eine der beiden ist eine Einnahme, die andere eine Ausgabe. Prüf, ob das die richtige Buchung ist.',
      );
  String get transferIsDeleted => text(
        en: 'The pending transaction belongs to a transfer. Merging deletes this transfer and its fees. The transaction on the other side stays.',
        de: 'Die ausstehende Transaktion gehört zu einer Überweisung. Beim Zusammenführen werden diese Überweisung und ihre Gebühren gelöscht. Die Transaktion auf der Gegenseite bleibt.',
      );
  String get unsavedEdits => text(
        en: 'You have unsaved changes that a merge would discard. Save or undo them first.',
        de: 'Du hast ungespeicherte Änderungen, die beim Zusammenführen verloren gehen. Speichere sie zuerst oder mach sie rückgängig.',
      );

  String get merged => text(
        en: 'Merged with the booking',
        de: 'Mit der Buchung zusammengeführt',
      );
  String get dismissed => text(
        en: 'Kept as separate transactions',
        de: 'Als getrennte Transaktionen beibehalten',
      );
  String get alreadyGone => text(
        en: 'This pending transaction no longer exists',
        de: 'Diese ausstehende Transaktion gibt es nicht mehr',
      );

  String get mergeFailed => text(
        en: 'Could not merge the transactions',
        de: 'Transaktionen konnten nicht zusammengeführt werden',
      );
  String get mergeUnknown => text(
        en: 'No answer from the server, so the transactions may be merged already. Check again once you are online.',
        de: 'Keine Antwort vom Server, die Transaktionen sind vielleicht schon zusammengeführt. Prüf es noch einmal, wenn du online bist.',
      );
  String get dismissFailed => text(
        en: 'Could not dismiss the suggestion',
        de: 'Der Hinweis konnte nicht verworfen werden',
      );
  String get loadFailed => text(
        en: 'Could not load the booked transactions',
        de: 'Gebuchte Transaktionen konnten nicht geladen werden',
      );
  String get offline => text(
        en: 'No connection to the server',
        de: 'Keine Verbindung zum Server',
      );
  String get unsupported => text(
        en: "Your server can't do this yet. Update it first.",
        de: 'Dein Server kann das noch nicht. Aktualisiere ihn zuerst.',
      );
}
