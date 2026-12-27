import '../api/fork_api_client.dart';
import 'feature_strings.dart';

/// The entries in the settings and the pages behind them.
class AccountSettingsStrings extends FeatureStrings {
  const AccountSettingsStrings(super.locale);
  AccountSettingsStrings.of(super.context) : super.of();

  String get profile => text(en: 'Profile', de: 'Profil');
  String get profileSubtitle => text(en: 'Name, email and picture', de: 'Name, E-Mail und Bild');
  String get household => text(en: 'Household', de: 'Haushalt');
  String get householdSubtitle => text(
        en: 'Currencies, region, budget month and shared settings',
        de: 'Währungen, Region, Budgetmonat und gemeinsame Einstellungen',
      );
  String get display => text(en: 'Display and preferences', de: 'Anzeige und Funktionen');
  String get displaySubtitle => text(
        en: 'AI, preview features and the web app',
        de: 'KI, Vorschaufunktionen und die Web-App',
      );
  String get notSet => text(en: 'Not set', de: 'Nicht festgelegt');
  String get search => text(en: 'Search', de: 'Suchen');
  String get nothingFound => text(en: 'Nothing found', de: 'Nichts gefunden');
  String get name => text(en: 'Name', de: 'Name');
  String get firstName => text(en: 'First name', de: 'Vorname');
  String get lastName => text(en: 'Last name', de: 'Nachname');
  String get email => text(en: 'Email', de: 'E-Mail');
  String get emailHint => text(
        en: 'Your server may send a link to the new address first. The change applies once '
            'you have opened it.',
        de: 'Dein Server schickt eventuell zuerst einen Link an die neue Adresse. Die '
            'Änderung gilt, sobald du ihn geöffnet hast.',
      );
  String get emailInvalid => text(en: 'Enter an email address', de: 'Gib eine E-Mail-Adresse ein');
  String get resendConfirmation => text(en: 'Send the email again', de: 'Mail noch einmal senden');
  String get confirmationSent => text(en: 'The email is on its way', de: 'Die Mail ist unterwegs');
  String get role => text(en: 'Role', de: 'Rolle');
  String get addPicture => text(en: 'Add a picture', de: 'Bild hinzufügen');
  String get changePicture => text(en: 'Change picture', de: 'Bild ändern');
  String get removePicture => text(en: 'Remove', de: 'Entfernen');
  String get removePictureQuestion => text(en: 'Remove your picture?', de: 'Dein Bild entfernen?');
  String get removePictureExplanation => text(
        en: 'Your initial is shown instead.',
        de: 'Stattdessen erscheint dein Anfangsbuchstabe.',
      );
  String get pictureType => text(
        en: 'Choose a JPEG or PNG picture',
        de: 'Wähl ein Bild im Format JPEG oder PNG',
      );
  String get householdName => text(en: 'Household name', de: 'Haushaltsname');
  String get groupName => text(en: 'Group name', de: 'Gruppenname');
  String get baseCurrency => text(en: 'Base currency', de: 'Basiswährung');
  String get baseCurrencyHint => text(
        en: 'Chosen when the household was set up',
        de: 'Wurde beim Einrichten des Haushalts gewählt',
      );
  String get additionalCurrencies => text(en: 'Additional currencies', de: 'Weitere Währungen');
  String get currencies => text(en: 'Currencies', de: 'Währungen');
  String get currenciesHint => text(
        en: 'Choose which currencies accounts and the money fields of the web app offer.',
        de: 'Wähl, welche Währungen bei Konten und in den Geldfeldern der Web-App erscheinen.',
      );
  String get selectAll => text(en: 'Select all', de: 'Alle auswählen');
  String get baseCurrencyOnly => text(en: 'Base currency only', de: 'Nur Basiswährung');
  String get country => text(en: 'Country', de: 'Land');
  String get timezone => text(en: 'Time zone', de: 'Zeitzone');
  String get dateFormat => text(en: 'Date format', de: 'Datumsformat');
  String get serverLanguage => text(en: 'Language of the server', de: 'Sprache des Servers');
  String get serverLanguageHint => text(
        en: 'For what the server writes, such as insights and notifications',
        de: 'Für das, was der Server schreibt, zum Beispiel Insights und Benachrichtigungen',
      );
  String get budget => text(en: 'Budget', de: 'Budget');
  String get monthStart => text(en: 'Budget month starts on', de: 'Budgetmonat beginnt am');
  String get monthStartHint => text(
        en: 'Budgets and “This month” count from this day',
        de: 'Budgets und „Dieser Monat“ zählen ab diesem Tag',
      );
  String get investmentAsSpending => text(
        en: 'Count investing as spending',
        de: 'Investieren als Ausgabe zählen',
      );
  String get investmentAsSpendingHint => text(
        en: 'Money that goes to investment accounts counts as spending in budgets, reports '
            'and cash flow.',
        de: 'Geld, das auf Anlagekonten fließt, zählt in Budgets, Berichten und im Cashflow '
            'als Ausgabe.',
      );
  String get personalBudgets => text(en: 'Personal budgets', de: 'Persönliche Budgets');
  String get personalBudgetsHint => text(
        en: 'Preview: every member can keep a budget of their own.',
        de: 'Vorschau: Jedes Mitglied kann ein eigenes Budget führen.',
      );
  String get householdBudget => text(en: 'Household budget', de: 'Haushaltsbudget');
  String get householdBudgetHint => text(
        en: 'Keep a shared budget beside the personal ones.',
        de: 'Neben den persönlichen Budgets ein gemeinsames führen.',
      );
  String get budgetSharing => text(
        en: 'Who sees your personal budget',
        de: 'Wer dein persönliches Budget sieht',
      );
  String get budgetSharingNoMembers => text(
        en: 'There are no other members to share it with',
        de: 'Es gibt keine weiteren Mitglieder, mit denen du teilen kannst',
      );
  String get budgetSharingFailed => text(
        en: 'Could not load who sees your personal budget',
        de: 'Wer dein persönliches Budget sieht, konnte nicht geladen werden',
      );
  String get noAccess => text(en: 'No access', de: 'Kein Zugriff');
  String get mayView => text(en: 'View only', de: 'Nur ansehen');
  String get mayEdit => text(en: 'Can edit', de: 'Darf bearbeiten');
  String get accountsAndTransactions => text(
        en: 'Accounts and transactions',
        de: 'Konten und Transaktionen',
      );
  String get newAccounts => text(
        en: 'Default for new accounts',
        de: 'Voreinstellung für neue Konten',
      );
  String get sharedByDefault => text(
        en: 'Share with all members',
        de: 'Mit allen Mitgliedern teilen',
      );
  String get privateByDefault => text(
        en: 'Keep private by default',
        de: 'Standardmäßig privat halten',
      );
  String get autoNames => text(
        en: 'Generate transaction names',
        de: 'Transaktionsnamen automatisch erzeugen',
      );
  String get autoNamesHint => text(
        en: 'A new transaction without a name gets one from its category and merchant.',
        de: 'Eine neue Transaktion ohne Namen bekommt ihn aus Kategorie und Händler.',
      );
  String get manualReconciliation => text(en: 'Manual reconciliation', de: 'Manueller Abgleich');
  String get manualReconciliationHint => text(
        en: 'Preview: the web app shows reconcile controls on accounts you keep by hand.',
        de: 'Vorschau: Die Web-App zeigt Steuerelemente zum Abgleich bei manuell geführten Konten.',
      );
  String get features => text(en: 'Features', de: 'Funktionen');
  String get ai => text(en: 'AI assistant', de: 'KI-Assistent');
  String get aiHint => text(
        en: 'Your questions and the data they need go to the AI provider your server uses.',
        de: 'Deine Fragen und die Daten dafür gehen an den KI-Anbieter, den dein Server nutzt.',
      );
  String get aiUnavailable => text(
        en: 'No AI is set up on your server.',
        de: 'Auf deinem Server ist keine KI eingerichtet.',
      );
  String get previewFeatures => text(en: 'Preview features', de: 'Vorschaufunktionen');
  String get previewFeaturesHint => text(
        en: 'Try features that are still being worked on, such as insights and bills.',
        de: 'Probier Funktionen aus, die noch in Arbeit sind, zum Beispiel Insights und '
            'Rechnungen.',
      );
  String get webApp => text(en: 'Only in the web app', de: 'Nur in der Web-App');
  String get webLanguage => text(en: 'Language of the web app', de: 'Sprache der Web-App');
  String get webLanguageHint => text(
        en: 'This app follows the language of your phone',
        de: 'Diese App folgt der Sprache deines Telefons',
      );
  String get browserLanguage => text(en: 'Browser language', de: 'Browsersprache');
  String get accountOrder => text(
        en: 'Default account order',
        de: 'Standardreihenfolge der Konten',
      );
  String get accountOrderHint => text(
        en: 'This app follows the manual order only',
        de: 'Diese App übernimmt nur die manuelle Reihenfolge',
      );
  String get splitGrouped => text(
        en: 'Group split transactions',
        de: 'Geteilte Transaktionen gruppieren',
      );
  String get splitGroupedHint => text(
        en: 'Lists the parts together under the original transaction.',
        de: 'Zeigt die Teile gebündelt unter ihrer Ursprungsbuchung.',
      );
  String get balanceUpdates => text(
        en: 'Synced balance updates',
        de: 'Synchronisierte Saldenstände',
      );
  String get balanceUpdatesHint => text(
        en: 'Always lists the daily balances that bank syncing records in linked accounts.',
        de: 'Zeigt die täglichen Salden, die die Banksynchronisierung erfasst, immer in '
            'verknüpften Konten.',
      );
  String get ruleSuggestions => text(en: 'Rule suggestions', de: 'Regelvorschläge');
  String get ruleSuggestionsHint => text(
        en: 'Offers to create a rule after you change a transaction’s category.',
        de: 'Bietet nach einer Kategorieänderung an, eine Regel anzulegen.',
      );
  String get _noConnection => text(
        en: 'No connection to the server',
        de: 'Keine Verbindung zum Server',
      );
  String get _unsupported => text(
        en: 'Your server cannot change settings from the app yet. Update it, or use the web app.',
        de: 'Dein Server kann Einstellungen noch nicht über die App ändern. Aktualisiere ihn '
            'oder nutz die Web-App.',
      );
  String get _gone => text(
        en: 'This entry no longer exists, or you may not see it any more',
        de: 'Diesen Eintrag gibt es nicht mehr, oder du darfst ihn nicht mehr sehen',
      );
  String get _loadFailed => text(
        en: 'Could not load the settings',
        de: 'Die Einstellungen konnten nicht geladen werden',
      );
  String get _saveFailed => text(
        en: 'Could not save the setting',
        de: 'Die Einstellung konnte nicht gespeichert werden',
      );
  String get _notAllowed => text(
        en: 'You may not change this setting',
        de: 'Du darfst diese Einstellung nicht ändern',
      );
  String get _tooManyTries => text(
        en: 'Too many tries. Wait a minute, then try again.',
        de: 'Zu viele Versuche. Warte eine Minute und versuch es dann noch einmal.',
      );
  String get _offlineHint => text(
        en: 'Offline, showing the last loaded settings. You can change them once you are '
            'connected again.',
        de: 'Offline, zuletzt geladene Einstellungen. Ändern kannst du sie, sobald du wieder '
            'verbunden bist.',
      );

  String emailPending(String address) => text(
        en: 'Open the link sent to $address to confirm your new address.',
        de: 'Öffne den Link in der Mail an $address, um die neue Adresse zu bestätigen.',
      );
  String roleName(String role) => switch (role) {
        'admin' => 'Admin',
        'super_admin' => text(en: 'Super admin', de: 'Super-Admin'),
        'guest' => text(en: 'Guest', de: 'Gast'),
        _ => text(en: 'Member', de: 'Mitglied'),
      };
  String additionalCurrencyCount(int count) =>
      count == 0
          ? text(en: 'None selected', de: 'Keine ausgewählt')
          : text(en: '$count selected', de: '$count ausgewählt');
  String dayOfMonth(int day) => text(en: 'Day $day', de: '$day.');

  String loadFailure(ForkApiException error) => _failure(error) ?? _loadFailed;
  String outdated(ForkApiException error) =>
      error.isNetworkError ? _offlineHint : loadFailure(error);

  String get _appSignInRequired => text(
        en: 'You are signed in with an API key. Sign in with your email and password to change this.',
        de: 'Du bist mit einem API-Schlüssel angemeldet. Melde dich mit E-Mail und Passwort an, '
            'um das zu ändern.',
      );

  String failure(ForkApiException error) {
    if (error.statusCode == 403) return _failure(error) ?? _notAllowed;
    final isServerFault = (error.statusCode ?? 0) >= 500;
    return _failure(error) ?? (isServerFault ? _saveFailed : error.message ?? _saveFailed);
  }

  String? _failure(ForkApiException error) {
    if (error.isUnsentWrite) return neverSent;
    if (error.isUnauthorized) return signInAgain;
    if (error.isNetworkError) return _noConnection;
    if (error.errorCode == 'app_sign_in_required') return _appSignInRequired;
    if (error.errorCode == 'record_not_found') return _gone;
    return switch (error.statusCode) {
      404 => _unsupported,
      429 => _tooManyTries,
      _ => null,
    };
  }
}
