import 'transfer_strings.dart';

class TransferReviewStrings extends TransferStrings {
  const TransferReviewStrings(super.locale);
  TransferReviewStrings.of(super.context) : super.of();

  String get title => text(en: 'Auto matches', de: 'Automatischer Abgleich');
  String get moreSubtitle => text(
        en: 'Review transfers between your accounts',
        de: 'Überweisungen zwischen deinen Konten prüfen',
      );

  String get matchAutomatically => text(
        en: 'Match transfers automatically',
        de: 'Überweisungen automatisch abgleichen',
      );
  String get matchAutomaticallyDescription => text(
        en: 'Suggests transfers between your accounts after every sync. They only count once you confirm them.',
        de: 'Schlägt nach jeder Synchronisierung Überweisungen zwischen deinen Konten vor. Sie zählen erst, wenn du sie bestätigst.',
      );
  String get adminOnly => text(
        en: 'Only admins can change this setting.',
        de: 'Nur Admins können diese Einstellung ändern.',
      );
  String get switchOffQuestion => text(
        en: 'Stop matching transfers?',
        de: 'Automatischen Abgleich ausschalten?',
      );
  String get switchOffWarning => text(
        en: 'All open suggestions of your whole household are removed, including any you cannot see here. Their transactions stay.',
        de: 'Alle offenen Vorschläge deines ganzen Haushalts werden entfernt, auch solche, die du hier nicht siehst. Ihre Transaktionen bleiben.',
      );
  String get switchOff => text(en: 'Switch off', de: 'Ausschalten');

  String get empty => text(en: 'Nothing to review', de: 'Nichts zu prüfen');
  String get emptyExplanation => text(
        en: 'When a sync finds a likely transfer between two of your accounts, it shows up here.',
        de: 'Wenn eine Synchronisierung eine wahrscheinliche Überweisung zwischen zwei deiner Konten erkennt, erscheint sie hier.',
      );
  String get loadFailed => text(
        en: 'Could not load the suggestions',
        de: 'Die Vorschläge konnten nicht geladen werden',
      );

  String get selectAll => text(en: 'Select all', de: 'Alle auswählen');
  String get needsBothAccounts => text(
        en: 'You need write access to both accounts to answer this.',
        de: 'Du brauchst Schreibzugriff auf beide Konten, um das zu beantworten.',
      );
  String confirmCount(int count) =>
      count == 0 ? confirm : text(en: 'Confirm ($count)', de: 'Bestätigen ($count)');
  String rejectCount(int count) =>
      count == 0 ? reject : text(en: 'Reject ($count)', de: 'Ablehnen ($count)');

  String confirmQuestion(int count) => text(
        en: 'Confirm $count transfers?',
        de: '$count Überweisungen bestätigen?',
      );
  String get confirmExplanation => text(
        en: 'Their transactions stop counting as income and spending.',
        de: 'Ihre Transaktionen zählen dann nicht mehr als Einnahme und Ausgabe.',
      );
  String rejectQuestion(int count) => text(
        en: count == 1 ? 'Reject this suggestion?' : 'Reject $count suggestions?',
        de: count == 1 ? 'Diesen Vorschlag ablehnen?' : '$count Vorschläge ablehnen?',
      );
  String get rejectExplanation => text(
        en: 'The transactions stay as they are, and Sure will not suggest these pairs again.',
        de: 'Die Transaktionen bleiben, wie sie sind, und Sure schlägt diese Paare nicht noch einmal vor.',
      );

  String confirmedCount(int count) => text(
        en: count == 1 ? 'Confirmed 1 transfer' : 'Confirmed $count transfers',
        de: count == 1 ? '1 Überweisung bestätigt' : '$count Überweisungen bestätigt',
      );
  String rejectedCount(int count) => text(
        en: count == 1 ? 'Rejected 1 transfer' : 'Rejected $count transfers',
        de: count == 1 ? '1 Überweisung abgelehnt' : '$count Überweisungen abgelehnt',
      );
  String get answerFailed => text(
        en: 'Could not save your answer',
        de: 'Deine Antwort konnte nicht gespeichert werden',
      );
  String get matchingIsOn => text(
        en: 'Transfers are matched automatically',
        de: 'Überweisungen werden automatisch abgeglichen',
      );
  String get matchingIsOff => text(
        en: 'Transfers are no longer matched',
        de: 'Überweisungen werden nicht mehr abgeglichen',
      );
  String get switchFailed => text(
        en: 'Could not change the setting',
        de: 'Die Einstellung konnte nicht geändert werden',
      );
}
