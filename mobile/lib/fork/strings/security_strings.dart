import 'feature_strings.dart';

/// How the user signs in: password, second factor and linked accounts.
class SecurityStrings extends FeatureStrings {
  const SecurityStrings(super.locale);
  SecurityStrings.of(super.context) : super.of();

  String get title => text(en: 'Sign-in and security', de: 'Anmeldung und Sicherheit');
  String get subtitle => text(
        en: 'Password, two-factor sign-in and linked accounts',
        de: 'Passwort, Zwei-Faktor-Anmeldung und verbundene Konten',
      );
  String get password => text(en: 'Password', de: 'Passwort');
  String get changePassword => text(en: 'Change password', de: 'Passwort ändern');
  String get changePasswordHint => text(
        en: 'Signs you out in every browser and on every other device',
        de: 'Meldet dich in jedem Browser und auf allen anderen Geräten ab',
      );
  String get managedElsewhere => text(
        en: 'Your identity provider manages this',
        de: 'Das verwaltet dein Identitätsanbieter',
      );
  String get currentPassword => text(en: 'Current password', de: 'Aktuelles Passwort');
  String get newPassword => text(en: 'New password', de: 'Neues Passwort');
  String get newPasswordHint => text(en: 'At least 8 characters', de: 'Mindestens 8 Zeichen');
  String get repeatPassword => text(en: 'Repeat new password', de: 'Neues Passwort wiederholen');
  String get passwordMissing => text(en: 'Enter your password', de: 'Gib dein Passwort ein');
  String get passwordTooShort => text(
        en: 'Use at least 8 characters',
        de: 'Nimm mindestens 8 Zeichen',
      );
  String get passwordsDiffer => text(
        en: 'The passwords are not the same',
        de: 'Die Passwörter stimmen nicht überein',
      );
  String get showPassword => text(en: 'Show password', de: 'Passwort anzeigen');
  String get hidePassword => text(en: 'Hide password', de: 'Passwort verbergen');
  String get passwordChanged => text(
        en: 'Password changed. You are still signed in here.',
        de: 'Passwort geändert. Hier bleibst du angemeldet.',
      );
  String get passwordUnanswered => text(
        en: 'The server did not answer, so your password may have changed. If the app signs '
            'you out, sign in with the new one.',
        de: 'Der Server hat nicht geantwortet, dein Passwort ist also vielleicht schon '
            'geändert. Falls die App dich abmeldet, melde dich mit dem neuen an.',
      );
  String get twoFactor => text(en: 'Two-factor sign-in', de: 'Zwei-Faktor-Anmeldung');
  String get twoFactorOn => text(
        en: 'On. Signing in also asks for a code.',
        de: 'Aktiv. Beim Anmelden wird auch ein Code verlangt.',
      );
  String get twoFactorOff => text(
        en: 'Off. Only your password protects your account.',
        de: 'Inaktiv. Nur dein Passwort schützt dein Benutzerkonto.',
      );
  String get twoFactorUnavailable => text(
        en: 'Not available in the shared demo household',
        de: 'Im gemeinsamen Demo-Haushalt nicht verfügbar',
      );
  String get turnOnTwoFactor => text(
        en: 'Turn on two-factor sign-in',
        de: 'Zwei-Faktor-Anmeldung aktivieren',
      );
  String get turnOffTwoFactor => text(
        en: 'Turn off two-factor sign-in',
        de: 'Zwei-Faktor-Anmeldung deaktivieren',
      );
  String get turnOffExplanation => text(
        en: 'After that your password is enough to sign in. Your backup codes, passkeys and '
            'security keys are deleted.',
        de: 'Danach reicht dein Passwort zum Anmelden. Deine Backup-Codes, Passkeys und '
            'Sicherheitsschlüssel werden gelöscht.',
      );
  String get turnOn => text(en: 'Turn on', de: 'Aktivieren');
  String get turnOff => text(en: 'Turn off', de: 'Deaktivieren');
  String get twoFactorTurnedOff => text(
        en: 'Two-factor sign-in is off',
        de: 'Zwei-Faktor-Anmeldung ist deaktiviert',
      );
  String get addToAuthenticator => text(
        en: '1. Add Sure to your authenticator app',
        de: '1. Füg Sure zu deiner Authenticator-App hinzu',
      );
  String get openAuthenticator => text(
        en: 'Open authenticator app',
        de: 'Authenticator-App öffnen',
      );
  String get noAuthenticator => text(
        en: 'No authenticator app opened. Copy the key and enter it there.',
        de: 'Es hat sich keine Authenticator-App geöffnet. Kopier den Schlüssel und gib ihn dort ein.',
      );
  String get secretHint => text(
        en: 'Or enter this key there by hand:',
        de: 'Oder gib dort diesen Schlüssel von Hand ein:',
      );
  String get copyKey => text(en: 'Copy key', de: 'Schlüssel kopieren');
  String get keyCopied => text(en: 'Key copied', de: 'Schlüssel kopiert');
  String get confirmWithCode => text(
        en: '2. Confirm with a code',
        de: '2. Bestätige mit einem Code',
      );
  String get code => text(en: 'Code from the app', de: 'Code aus der App');
  String get codeMissing => text(en: 'Enter the 6-digit code', de: 'Gib den 6-stelligen Code ein');
  String get twoFactorUnanswered => text(
        en: 'The server did not answer. Go back and check whether two-factor sign-in is on. If '
            'so, turn it off and on again to get backup codes.',
        de: 'Der Server hat nicht geantwortet. Geh zurück und sieh nach, ob die '
            'Zwei-Faktor-Anmeldung aktiv ist. Wenn ja, schalte sie aus und wieder ein, damit '
            'du Backup-Codes bekommst.',
      );
  String get backupCodes => text(en: 'Backup codes', de: 'Backup-Codes');
  String get backupCodesExplanation => text(
        en: 'Two-factor sign-in is on. Keep these codes somewhere safe: each lets you sign in '
            'once without your authenticator app. They are shown only now.',
        de: 'Die Zwei-Faktor-Anmeldung ist aktiv. Bewahr diese Codes sicher auf: Mit jedem '
            'kannst du dich einmal ohne deine Authenticator-App anmelden. Sie werden nur jetzt '
            'angezeigt.',
      );
  String get copyCodes => text(en: 'Copy codes', de: 'Codes kopieren');
  String get codesCopied => text(en: 'Codes copied', de: 'Codes kopiert');
  String get codesSaved => text(en: 'I have saved them', de: 'Ich habe sie gesichert');
  String get leaveCodesQuestion => text(
        en: 'Have you saved the codes?',
        de: 'Hast du die Codes gesichert?',
      );
  String get leaveCodesExplanation => text(
        en: 'They cannot be shown again.',
        de: 'Sie lassen sich nicht noch einmal anzeigen.',
      );
  String get passkeys => text(
        en: 'Passkeys and security keys',
        de: 'Passkeys und Sicherheitsschlüssel',
      );
  String get passkeysHint => text(
        en: 'Opens the web app. Needs two-factor sign-in.',
        de: 'Öffnet die Web-App. Braucht die Zwei-Faktor-Anmeldung.',
      );
  String get linkedAccounts => text(en: 'Linked accounts', de: 'Verbundene Konten');
  String get noEmail => text(en: 'No email', de: 'Keine E-Mail');
  String get neverUsed => text(en: 'Never used', de: 'Nie verwendet');
  String lastUsed(String date) => text(en: 'Last used $date', de: 'Zuletzt verwendet: $date');
  String get onlySignIn => text(
        en: 'This is your only way to sign in, so it cannot be disconnected.',
        de: 'Du kannst dich nur damit anmelden, deshalb lässt es sich nicht trennen.',
      );
  String get disconnect => text(en: 'Disconnect', de: 'Trennen');
  String disconnectQuestion(String provider) => text(
        en: 'Disconnect $provider?',
        de: '$provider trennen?',
      );
  String get disconnectExplanation => text(
        en: 'You can no longer sign in with it. To link it again, sign in with this provider.',
        de: 'Du kannst dich dann nicht mehr damit anmelden. Zum erneuten Verbinden meldest du '
            'dich mit diesem Anbieter an.',
      );
  String disconnected(String provider) => text(
        en: '$provider disconnected',
        de: '$provider getrennt',
      );
}
