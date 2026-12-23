import 'feature_strings.dart';

class UnsentChangesStrings extends FeatureStrings {
  const UnsentChangesStrings(super.locale);
  UnsentChangesStrings.of(super.context) : super.of();

  String _changes(int count) => text(
        en: count == 1 ? '1 new or deleted transaction' : '$count new or deleted transactions',
        de: count == 1
            ? '1 neue oder gelöschte Transaktion'
            : '$count neue oder gelöschte Transaktionen',
      );

  String _notSent(int count) => text(
        en: '${_changes(count)} ${count == 1 ? 'is' : 'are'} not on the server yet.',
        de: '${_changes(count)} ${count == 1 ? 'ist' : 'sind'} noch nicht auf dem Server.',
      );

  String signOutWarning(int count) {
    final consequence = text(
      en: 'They stay on this phone until you sign in again, and are deleted if someone else '
          'signs in.',
      de: 'Sie bleiben auf diesem Handy, bis du dich wieder anmeldest, und werden gelöscht, '
          'wenn sich jemand anderes anmeldet.',
    );
    return '${_notSent(count)} $consequence';
  }

  String clearDataWarning(int count) {
    final consequence = text(
      en: 'Clearing the data deletes them for good.',
      de: 'Beim Löschen der Daten gehen sie endgültig verloren.',
    );
    return '${_notSent(count)} $consequence';
  }

  String get title => text(en: 'Changes not sent yet', de: 'Noch nicht gesendete Änderungen');

  String found(int count, {required bool hasTransfer}) => [
        if (count > 0) _notSent(count),
        if (hasTransfer)
          text(
            en: 'It is unknown whether the server has booked 1 transfer.',
            de: 'Bei 1 Überweisung ist unklar, ob der Server sie gebucht hat.',
          ),
      ].join(' ');

  String get origin => text(
        en: 'They are from an earlier sign-in, and the app cannot tell whether that was you.',
        de: 'Sie stammen von einer früheren Anmeldung, und die App kann nicht erkennen, '
            'ob du das warst.',
      );

  String foreign(int count) => text(
        en: '$count of them belong to accounts you have no access to. They can only be discarded.',
        de: '$count davon gehören zu Konten, auf die du keinen Zugriff hast. '
            'Sie können nur verworfen werden.',
      );

  String get discardWarning => text(
        en: 'What you discard is deleted from this phone for good.',
        de: 'Was du verwirfst, wird endgültig von diesem Handy gelöscht.',
      );

  String keepOwn(int count) => text(en: 'Keep $count', de: '$count behalten');
  String get discard => text(en: 'Discard', de: 'Verwerfen');
  String get accountsNotLoaded => text(
        en: 'Your accounts could not be loaded, so the app cannot tell which of them are yours.',
        de: 'Deine Konten konnten nicht geladen werden. Deshalb ist unklar, was davon dir gehört.',
      );
  String get settleFailed => text(
        en: 'That did not work. Nothing was sent.',
        de: 'Das hat nicht geklappt. Es wurde nichts gesendet.',
      );
}
