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
}
