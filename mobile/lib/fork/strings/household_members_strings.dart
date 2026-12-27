import 'feature_strings.dart';

class HouseholdMembersStrings extends FeatureStrings {
  const HouseholdMembersStrings(super.locale);
  HouseholdMembersStrings.of(super.context) : super.of();

  String get title => text(en: 'Members', de: 'Mitglieder');
  String get entryHint => text(
        en: 'Who belongs to the household, and invitations',
        de: 'Wer zum Haushalt gehört, und Einladungen',
      );
  String withYou(String name) => text(en: '$name (you)', de: '$name (du)');
  String get removeMember => text(en: 'Remove member', de: 'Mitglied entfernen');
  String removeMemberQuestion(String name) => text(
        en: 'Remove $name?',
        de: '$name entfernen?',
      );
  String get removeMemberExplanation => text(
        en: 'This deletes the person’s sign-in. It cannot be undone.',
        de: 'Damit wird das Benutzerkonto der Person gelöscht. Das lässt sich nicht rückgängig machen.',
      );
  String get remove => text(en: 'Remove', de: 'Entfernen');
  String memberRemoved(String name) => text(en: '$name removed', de: '$name entfernt');
  String get pendingInvitations => text(en: 'Pending invitations', de: 'Offene Einladungen');
  String pendingSubtitle(String role, String date) => text(
        en: '$role · valid until $date',
        de: '$role · gültig bis $date',
      );
  String get copyLink => text(en: 'Copy link', de: 'Link kopieren');
  String get linkCopied => text(
        en: 'Link copied. Whoever has it can join.',
        de: 'Link kopiert. Wer ihn hat, kann beitreten.',
      );
  String get cancelInvitation => text(en: 'Cancel invitation', de: 'Einladung zurückziehen');
  String cancelInvitationQuestion(String email) => text(
        en: 'Cancel the invitation for $email?',
        de: 'Einladung für $email zurückziehen?',
      );
  String get cancelInvitationExplanation => text(
        en: 'The link stops working.',
        de: 'Der Link funktioniert dann nicht mehr.',
      );
  String get invitationCancelled => text(
        en: 'Invitation cancelled',
        de: 'Einladung zurückgezogen',
      );
  String get invite => text(en: 'Invite', de: 'Einladen');
  String get inviteTitle => text(en: 'Invite people', de: 'Personen einladen');
  String get emails => text(en: 'Email addresses', de: 'E-Mail-Adressen');
  String get emailsHint => text(
        en: 'Separate several with commas or line breaks, 50 at most',
        de: 'Mehrere mit Kommas oder Zeilenumbrüchen trennen, höchstens 50',
      );
  String get emailsMissing => text(
        en: 'Enter at least one email address',
        de: 'Gib mindestens eine E-Mail-Adresse ein',
      );
  String get role => text(en: 'Role', de: 'Rolle');
  String get adminHint => text(
        en: 'Admins can only be invited one at a time.',
        de: 'Admins lassen sich nur einzeln einladen.',
      );
  String get inviteFailed => text(
        en: 'could not be invited',
        de: 'konnte nicht eingeladen werden',
      );
  String invited(int count) => text(
        en: count == 1 ? 'Invitation sent' : '$count invitations sent',
        de: count == 1 ? 'Einladung gesendet' : '$count Einladungen gesendet',
      );
  String get passOnLinks => text(
        en: 'Your server sends no mails for this. Copy the link under “Pending invitations” '
            'and pass it on.',
        de: 'Dein Server verschickt dafür keine Mails. Kopier den Link unter „Offene '
            'Einladungen“ und gib ihn weiter.',
      );
  String get inviteUnanswered => text(
        en: 'The server did not answer. Go back and check whether the invitation is there.',
        de: 'Der Server hat nicht geantwortet. Geh zurück und sieh nach, ob die Einladung da ist.',
      );
  String get sampleData => text(
        en: 'Reset and load sample data',
        de: 'Zurücksetzen und Beispieldaten laden',
      );
  String get sampleDataSubtitle => text(
        en: 'Deletes all data of the household and fills it with examples to try things out',
        de: 'Löscht alle Daten des Haushalts und füllt ihn mit Beispielen zum Ausprobieren',
      );
  String get sampleDataQuestion => text(
        en: 'Delete everything and load sample data?',
        de: 'Alles löschen und Beispieldaten laden?',
      );
  String get sampleDataExplanation => text(
        en: 'All accounts, transactions, categories and other data of the household are deleted '
            'for every member. This cannot be undone. The app then signs you out.',
        de: 'Alle Konten, Transaktionen, Kategorien und anderen Daten des Haushalts werden für '
            'alle Mitglieder gelöscht. Das lässt sich nicht rückgängig machen. Danach meldet '
            'die App dich ab.',
      );
  String get sampleDataAction => text(en: 'Delete everything', de: 'Alles löschen');
  String get sampleDataUnanswered => text(
        en: 'The server did not answer, so the reset may have been started. Check your accounts '
            'in a few minutes before you try again.',
        de: 'Der Server hat nicht geantwortet, das Zurücksetzen wurde also vielleicht schon '
            'gestartet. Sieh in ein paar Minuten nach deinen Konten, bevor du es noch einmal '
            'versuchst.',
      );
  String get sampleDataStarted => text(
        en: 'The sample data will be ready in a few minutes. Then sign in again.',
        de: 'Die Beispieldaten sind in wenigen Minuten da. Melde dich dann wieder an.',
      );
}
