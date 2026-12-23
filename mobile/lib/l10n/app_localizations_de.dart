// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get appTitle => 'Sure Finances';

  @override
  String get commonCancel => 'Abbrechen';

  @override
  String get commonSave => 'Speichern';

  @override
  String get commonTryAgain => 'Erneut versuchen';

  @override
  String get commonDelete => 'Löschen';

  @override
  String get commonAll => 'Alle';

  @override
  String get commonRefresh => 'Aktualisieren';

  @override
  String get commonClose => 'Schließen';

  @override
  String get commonUndo => 'Rückgängig';

  @override
  String get chatSuggestionNetWorth =>
      'Wie hoch ist mein aktuelles Nettovermögen?';

  @override
  String get chatSuggestionSpending =>
      'Wie haben sich meine Ausgaben diesen Monat verändert?';

  @override
  String get chatSuggestionSavings =>
      'Wie kann ich meine Sparquote verbessern?';

  @override
  String get chatSuggestionExpenses =>
      'Was waren zuletzt meine größten Ausgaben?';

  @override
  String get loginEmailLabel => 'E-Mail-Adresse';

  @override
  String get loginEmailRequired => 'Gib deine E-Mail-Adresse ein';

  @override
  String get loginEmailInvalid => 'Gib eine gültige E-Mail-Adresse ein';

  @override
  String get loginPasswordLabel => 'Passwort';

  @override
  String get loginPasswordRequired => 'Gib dein Passwort ein';

  @override
  String get loginSignIn => 'Anmelden';

  @override
  String get loginSignInWithGoogle => 'Mit Google anmelden';

  @override
  String get loginMfaLabel => 'Bestätigungscode';

  @override
  String get loginApiKeyLabel => 'API-Schlüssel';

  @override
  String get navHome => 'Start';

  @override
  String get navIntro => 'Einstieg';

  @override
  String get navAssistant => 'Assistent';

  @override
  String get navMore => 'Mehr';

  @override
  String get dashboardSyncError => 'Synchronisierung fehlgeschlagen';

  @override
  String get dashboardSyncFailed =>
      'Synchronisierung fehlgeschlagen. Versuch es noch einmal.';

  @override
  String get dashboardRefreshing => 'Konten werden aktualisiert …';

  @override
  String get dashboardAccountsUpdated => 'Konten aktualisiert';

  @override
  String get dashboardSyncing => 'Daten werden vom Server geladen …';

  @override
  String get dashboardSynced => 'Synchronisiert';

  @override
  String get dashboardErrorLoadingAccounts =>
      'Konten konnten nicht geladen werden';

  @override
  String get dashboardNoAccounts => 'Noch keine Konten';

  @override
  String get dashboardNoAccountsSubtitle =>
      'Füge in der Web-App Konten hinzu, um sie hier zu sehen.';

  @override
  String get dashboardFilterEmpty => 'Keine Konten passen zum aktuellen Filter';

  @override
  String get chatListTitle => 'Chats';

  @override
  String get chatListNewChat => 'Neuer Chat';

  @override
  String get chatListEmpty => 'Noch keine Chats';

  @override
  String get chatListEmptySubtitle =>
      'Starte eine Unterhaltung mit deinem KI-Assistenten';

  @override
  String get chatListDeleteTitle => 'Chat löschen';

  @override
  String get chatConversationNewTitle => 'Neue Unterhaltung';

  @override
  String get chatConversationMessageHint => 'Frag etwas zu deinen Finanzen …';

  @override
  String chatConversationGreetingWithName(String firstName) {
    return 'Hallo $firstName, wie kann ich dir helfen?';
  }

  @override
  String get chatConversationGreetingNoName =>
      'Hallo, wie kann ich dir helfen?';

  @override
  String get transactionFormNewTitle => 'Neue Transaktion';

  @override
  String get transactionFormTypeLabel => 'Typ';

  @override
  String get transactionFormTypeExpense => 'Ausgabe';

  @override
  String get transactionFormTypeIncome => 'Einnahme';

  @override
  String get transactionFormAmountLabel => 'Betrag';

  @override
  String get transactionFormAmountRequired => 'Gib einen Betrag ein';

  @override
  String get transactionFormAmountInvalid => 'Gib einen gültigen Betrag ein';

  @override
  String get transactionFormDateLabel => 'Datum';

  @override
  String get transactionFormNameLabel => 'Name';

  @override
  String get transactionFormCategoryLabel => 'Kategorie';

  @override
  String get transactionEditTitle => 'Transaktion bearbeiten';

  @override
  String get transactionEditNameLabel => 'Name';

  @override
  String get transactionEditNameRequired => 'Gib einen Namen ein';

  @override
  String get transactionEditNotesLabel => 'Notizen';

  @override
  String get transactionEditCategoryLabel => 'Kategorie';

  @override
  String get transactionEditMerchantLabel => 'Händler';

  @override
  String get transactionEditTagsLabel => 'Tags';

  @override
  String get transactionEditSaving => 'Wird gespeichert …';

  @override
  String get transactionsListDeleteTitle => 'Transaktion löschen';

  @override
  String transactionsListDeleteSingleContent(String name) {
    return 'Möchtest du „$name“ wirklich löschen?';
  }

  @override
  String get transactionsListDeleteMultiTitle => 'Transaktionen löschen';

  @override
  String get transactionsListDeleteMultiContent =>
      'Möchtest du die ausgewählten Transaktionen wirklich löschen?';

  @override
  String get transactionsListEmpty => 'Keine Transaktionen';

  @override
  String get transactionsListAuthFailed =>
      'Anmeldung fehlgeschlagen. Melde dich erneut an.';

  @override
  String get transactionsListNoTransactionsYet => 'Noch keine Transaktionen';

  @override
  String get transactionsListEmptyAddFirst =>
      'Tippe auf +, um deine erste Transaktion hinzuzufügen';

  @override
  String get transactionsListNoCategoryMatch =>
      'Keine Transaktionen in dieser Kategorie';

  @override
  String get transactionsListRetry => 'Erneut versuchen';

  @override
  String get transactionsListDeletedSuccess => 'Transaktion gelöscht';

  @override
  String get transactionsListSingleDeleteFailed =>
      'Transaktion konnte nicht gelöscht werden';

  @override
  String transactionsListDeletedMulti(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Transaktionen gelöscht',
      one: '$count Transaktion gelöscht',
    );
    return '$_temp0';
  }

  @override
  String get transactionsListDeleteFailed =>
      'Transaktionen konnten nicht gelöscht werden';

  @override
  String get transactionsListDeleteNoToken =>
      'Löschen fehlgeschlagen: Du bist nicht angemeldet';

  @override
  String get transactionsListUndoTitle => 'Transaktion zurücknehmen';

  @override
  String get transactionsListUndoRemovePending =>
      'Diese noch nicht synchronisierte Transaktion entfernen?';

  @override
  String get transactionsListUndoRestoreConfirm =>
      'Diese Transaktion wiederherstellen?';

  @override
  String get transactionsListUndoPendingRemoved =>
      'Nicht synchronisierte Transaktion entfernt';

  @override
  String get transactionsListUndoRestored => 'Transaktion wiederhergestellt';

  @override
  String get transactionsListUndoFailed =>
      'Die Transaktion konnte nicht zurückgenommen werden';

  @override
  String get settingsSectionDisplay => 'Darstellung';

  @override
  String get settingsSectionConnection => 'Verbindung';

  @override
  String get settingsSectionDataManagement => 'Datenverwaltung';

  @override
  String get settingsSectionSecurity => 'Sicherheit';

  @override
  String get settingsSectionDangerZone => 'Gefahrenbereich';

  @override
  String get settingsThemeLabel => 'Design';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Hell';

  @override
  String get settingsThemeDark => 'Dunkel';

  @override
  String get settingsProxyHeadersLabel => 'Eigene Proxy-Header';

  @override
  String get settingsPrivacyHideAmountsLabel => 'Beträge ausblenden';

  @override
  String get settingsPrivacyHideAmountsContent =>
      'Verdeckt Geldbeträge in der ganzen App';

  @override
  String get settingsBiometricLabel => 'Biometrische Sperre';

  @override
  String get settingsBiometricEnable => 'Biometrische Sperre aktivieren?';

  @override
  String get settingsBiometricEnableContent =>
      'Verlangt beim Zurückkehren in die App eine biometrische Bestätigung.';

  @override
  String get settingsCheckForUpdates => 'Nach Updates suchen';

  @override
  String get settingsUpdateAvailableTitle => 'Update verfügbar';

  @override
  String settingsUpdateAvailableContent(String version) {
    return 'Version $version ist verfügbar. Jetzt aktualisieren?';
  }

  @override
  String get settingsUpdateNewerVersionFallback => 'mit höherer Nummer';

  @override
  String get settingsUpdateNow => 'Jetzt aktualisieren';

  @override
  String get settingsNoUpdateAvailable => 'Du hast die neueste Version.';

  @override
  String get settingsUpdateError =>
      'Die Suche nach Updates ist fehlgeschlagen.';

  @override
  String get settingsClearDataTitle => 'Lokale Daten löschen';

  @override
  String get settingsClearDataContent =>
      'Alle lokal gespeicherten Daten werden entfernt. Deine Daten auf dem Server bleiben erhalten.';

  @override
  String get settingsClearData => 'Daten löschen';

  @override
  String get settingsClearDataSuccess => 'Lokale Daten gelöscht';

  @override
  String get settingsDeleteAccountTitle => 'Benutzerkonto löschen';

  @override
  String get settingsDeleteAccount => 'Benutzerkonto löschen';

  @override
  String get settingsSignOutTitle => 'Abmelden';

  @override
  String get settingsSignOutContent => 'Möchtest du dich wirklich abmelden?';

  @override
  String get settingsSignOut => 'Abmelden';

  @override
  String get settingsDebugLogs => 'Debug-Protokolle';

  @override
  String get ssoOnboardingTitle => 'Konto verknüpfen';

  @override
  String get ssoOnboardingTabLink => 'Verknüpfen';

  @override
  String get ssoOnboardingTabCreate => 'Neu erstellen';

  @override
  String get ssoOnboardingFirstNameLabel => 'Vorname';

  @override
  String get ssoOnboardingLastNameLabel => 'Nachname';

  @override
  String get ssoOnboardingLinkButton => 'Konto verknüpfen';

  @override
  String get ssoOnboardingCreateButton => 'Konto erstellen';

  @override
  String get ssoOnboardingAcceptInvitation => 'Einladung annehmen';

  @override
  String get calendarTitle => 'Kontokalender';

  @override
  String get calendarAccountTypeSection => 'Kontotyp';

  @override
  String get calendarSegmentAssets => 'Vermögen';

  @override
  String get calendarSegmentLiabilities => 'Schulden';

  @override
  String get calendarSelectAccount => 'Konto auswählen';

  @override
  String get calendarMonthlyChange => 'Veränderung im Monat';

  @override
  String get calendarNoTransactions => 'Keine Transaktionen an diesem Tag';

  @override
  String get moreCalendar => 'Kontokalender';

  @override
  String get moreCalendarSubtitle =>
      'Monatliche Veränderungen je Konto ansehen';

  @override
  String get moreRecentTransactions => 'Letzte Transaktionen';

  @override
  String get moreRecentTransactionsSubtitle =>
      'Letzte Transaktionen aller Konten ansehen';

  @override
  String get biometricTitle => 'App gesperrt';

  @override
  String get biometricSubtitle => 'Bestätige deine Identität, um fortzufahren';

  @override
  String get biometricUnlock => 'Entsperren';

  @override
  String get biometricAuthenticating => 'Wird geprüft …';

  @override
  String get biometricLogOut => 'Abmelden';

  @override
  String get backendConfigTitle => 'Konfiguration';

  @override
  String get backendConfigSubtitle => 'Ändere die URL deines Sure-Servers';

  @override
  String get backendConfigExampleUrlsLabel => 'Beispiel-URLs';

  @override
  String get backendConfigUrlLabel => 'URL des Sure-Servers';

  @override
  String get backendConfigUrlHint => 'https://app.sure.am';

  @override
  String get backendConfigProxyHeadersLabel => 'Eigene Proxy-Header';

  @override
  String get backendConfigProxyHeadersSubtitle =>
      'Optionale Header für einen Reverse Proxy oder ein Auth-Gateway';

  @override
  String backendConfigProxyHeadersCount(int count) {
    return '$count eingerichtet';
  }

  @override
  String get backendConfigTesting => 'Wird getestet …';

  @override
  String get backendConfigTestButton => 'Verbindung testen';

  @override
  String get backendConfigContinueButton => 'Weiter';

  @override
  String get backendConfigChangeHint =>
      'Du kannst das später in den Einstellungen ändern.';

  @override
  String get recentTransactionsTitle => 'Letzte Transaktionen';

  @override
  String get recentTransactionsEmpty => 'Keine Transaktionen';

  @override
  String get recentTransactionsDisplayLimit => 'Anzahl der Einträge';

  @override
  String recentTransactionsShowN(int count) {
    return '$count anzeigen';
  }

  @override
  String get recentTransactionsPullToRefresh =>
      'Zum Aktualisieren nach unten ziehen';

  @override
  String get logViewerTitle => 'Debug-Protokolle';

  @override
  String get logViewerFilterAll => 'Alle';

  @override
  String get logViewerFilterInfo => 'Info';

  @override
  String get logViewerFilterWarning => 'Warnung';

  @override
  String get logViewerFilterError => 'Fehler';

  @override
  String get logViewerFilterDebug => 'Debug';

  @override
  String get logViewerAutoScrollEnable => 'Automatisches Scrollen einschalten';

  @override
  String get logViewerAutoScrollDisable => 'Automatisches Scrollen ausschalten';

  @override
  String get logViewerCopyLogs => 'Protokolle kopieren';

  @override
  String get logViewerClearLogs => 'Protokolle leeren';

  @override
  String get logViewerLogsCopied => 'Protokolle in die Zwischenablage kopiert';

  @override
  String get logViewerEmpty => 'Noch keine Protokolle';

  @override
  String get connectivityOffline => 'Du bist offline';

  @override
  String connectivityPendingSync(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Transaktionen noch nicht synchronisiert',
      one: '$count Transaktion noch nicht synchronisiert',
    );
    return '$_temp0';
  }

  @override
  String get connectivitySyncNow => 'Synchronisieren';

  @override
  String get proxyHeadersAddHeader => 'Header hinzufügen';

  @override
  String get proxyHeadersNameLabel => 'Header-Name';

  @override
  String get proxyHeadersNameHint => 'X-Auth-Token';

  @override
  String get proxyHeadersValueLabel => 'Header-Wert';

  @override
  String get proxyHeadersRemove => 'Header entfernen';

  @override
  String get accountDetailRefreshTooltip => 'Kontodetails aktualisieren';

  @override
  String get accountDetailRecentBalanceHistory => 'Kontostandsverlauf';

  @override
  String get accountDetailTopHoldings => 'Top-Positionen';

  @override
  String get accountDetailHoldingFallback => 'Position';

  @override
  String accountDetailCashChip(String amount) {
    return 'Barmittel $amount';
  }

  @override
  String get biometricLockFailedRetry =>
      'Bestätigung fehlgeschlagen. Tippe auf „Entsperren“, um es noch einmal zu versuchen.';

  @override
  String get settingsBiometricVerifyReason =>
      'Bestätige deine Identität, um die App-Sperre zu aktivieren';

  @override
  String get settingsBiometricFailed =>
      'Biometrische Bestätigung fehlgeschlagen.';

  @override
  String get settingsUpdateOpenStoreError =>
      'Der Link zum Store konnte nicht geöffnet werden';

  @override
  String get settingsClearDataFailed =>
      'Lokale Daten konnten nicht gelöscht werden.';

  @override
  String get settingsClearDataSuccessDetailed =>
      'Lokale Daten gelöscht. Zieh nach unten, um sie neu vom Server zu laden.';

  @override
  String get settingsContactOpenLinkError =>
      'Der Link konnte nicht geöffnet werden';

  @override
  String get settingsResetAccountContent =>
      'Das Zurücksetzen löscht alle deine Konten, Kategorien, Händler, Tags und andere Daten, behält aber dein Benutzerkonto.\n\nDiese Aktion kann nicht rückgängig gemacht werden. Möchtest du fortfahren?';

  @override
  String get settingsResetAccount => 'Benutzerkonto zurücksetzen';

  @override
  String get settingsResetAccountInitiated =>
      'Dein Benutzerkonto wird zurückgesetzt. Das kann einen Moment dauern.';

  @override
  String get settingsResetAccountFailed =>
      'Das Benutzerkonto konnte nicht zurückgesetzt werden';

  @override
  String get settingsDeleteAccountConfirmContent =>
      'Das Löschen deines Benutzerkontos entfernt dauerhaft alle deine Daten und kann nicht rückgängig gemacht werden.\n\nMöchtest du dein Benutzerkonto wirklich löschen?';

  @override
  String get settingsDeleteAccountFailed =>
      'Das Benutzerkonto konnte nicht gelöscht werden';

  @override
  String get settingsProxyHeadersNote =>
      'Die App sendet diese Header mit API-Anfragen. SSO-Seiten im externen Browser erhalten sie möglicherweise nicht.';

  @override
  String get settingsProxyHeadersSaved => 'Eigene Proxy-Header gespeichert';

  @override
  String get settingsProxyHeadersSaveFailed =>
      'Eigene Proxy-Header konnten nicht gespeichert werden.';

  @override
  String settingsAppVersion(String version) {
    return 'App-Version: $version';
  }

  @override
  String get settingsCheckForUpdatesSubtitle =>
      'Prüfen, ob es eine neuere Version gibt';

  @override
  String get settingsContactUs => 'Kontakt';

  @override
  String get settingsDebugLogsSemantics => 'Debug-Protokolle öffnen';

  @override
  String get settingsDebugLogsSubtitle => 'Diagnoseprotokolle der App ansehen';

  @override
  String get settingsGroupByAccountType => 'Nach Kontotyp gruppieren';

  @override
  String get settingsGroupByAccountTypeSubtitle =>
      'Fasst Konten nach Typ zusammen (Krypto, Bank usw.)';

  @override
  String get settingsProxyHeadersTileTitle => 'Eigene Proxy-Header';

  @override
  String get settingsProxyHeadersTileSubtitleEmpty =>
      'Optionale Header für einen Reverse Proxy oder ein Auth-Gateway';

  @override
  String settingsProxyHeadersTileSubtitleCount(int count) {
    return '$count eingerichtet';
  }

  @override
  String get settingsClearDataTileSubtitle =>
      'Entfernt alle zwischengespeicherten Transaktionen und Konten';

  @override
  String get settingsResetAccountTileSubtitle =>
      'Löscht alle Konten, Kategorien, Händler und Tags, behält aber dein Benutzerkonto';

  @override
  String get settingsDeleteAccountTileSubtitle =>
      'Entfernt dauerhaft alle deine Daten. Das kann nicht rückgängig gemacht werden.';

  @override
  String get settingsUserFallback => 'Benutzer';

  @override
  String chatListDeleteMultiContent(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Chats löschen? Das kann nicht rückgängig gemacht werden.',
      one: '$count Chat löschen? Das kann nicht rückgängig gemacht werden.',
    );
    return '$_temp0';
  }

  @override
  String get chatListDeletedSuccess => 'Chats gelöscht';

  @override
  String get chatListDeleteFailed => 'Chats konnten nicht gelöscht werden';

  @override
  String get chatListIncomplete =>
      'Vielleicht fehlen einige Chats. Die Liste wurde nicht vollständig geladen.';

  @override
  String get chatListError => 'Chats konnten nicht geladen werden';

  @override
  String get chatListJustNow => 'Gerade eben';

  @override
  String chatListDeleteSingleContent(String title) {
    return 'Möchtest du „$title“ wirklich löschen?';
  }

  @override
  String get loginSignUpOpenError =>
      'Die Registrierungsseite konnte nicht geöffnet werden';

  @override
  String get loginApiKeyDialogTitle => 'Anmeldung mit API-Schlüssel';

  @override
  String get loginApiKeyDialogBody =>
      'Gib deinen API-Schlüssel ein, um dich anzumelden.';

  @override
  String get loginApiKeyInvalid => 'Ungültiger API-Schlüssel';

  @override
  String get loginApiKeySignIn => 'Anmelden';

  @override
  String get loginDemoOrSignUpPrefix => 'Demo-Konto oder ';

  @override
  String get loginSignUpLink => 'registrieren';

  @override
  String get loginSignUpSuffix => '!';

  @override
  String get loginMfaInfo =>
      'Die Zwei-Faktor-Authentifizierung ist aktiv. Gib deinen Code ein.';

  @override
  String get loginMfaCodeRequired => 'Gib deinen Bestätigungscode ein';

  @override
  String get loginOrDivider => 'oder';

  @override
  String get loginServerUrlHeading => 'URL des Sure-Servers:';

  @override
  String get loginApiKeyLoginButton => 'Mit API-Schlüssel anmelden';

  @override
  String get loginBackendSettingsTooltip => 'Servereinstellungen';

  @override
  String get transactionEditSessionExpired =>
      'Sitzung abgelaufen. Melde dich erneut an.';

  @override
  String get transactionEditUpdated => 'Transaktion aktualisiert';

  @override
  String get transactionEditUpdateFailed =>
      'Transaktion konnte nicht aktualisiert werden';

  @override
  String transactionEditNameMaxLength(int max) {
    return 'Der Name darf höchstens $max Zeichen lang sein';
  }

  @override
  String get transactionEditNameInvalidChars =>
      'Der Name enthält nicht unterstützte Zeichen';

  @override
  String transactionEditNotesMaxLength(int max) {
    return 'Die Notizen dürfen höchstens $max Zeichen lang sein';
  }

  @override
  String get transactionEditNotesInvalidChars =>
      'Die Notizen enthalten nicht unterstützte Zeichen';

  @override
  String get transactionEditNoCategory => 'Keine Kategorie';

  @override
  String get transactionEditCurrentCategory => 'Aktuelle Kategorie';

  @override
  String get transactionEditNoMerchant => 'Kein Händler';

  @override
  String get transactionEditCurrentMerchant => 'Aktueller Händler';

  @override
  String get transactionEditNoTags => 'Keine Tags verfügbar';

  @override
  String get transactionEditUnknownTag => 'Unbekannter Tag';

  @override
  String get transactionEditSyncedOnly =>
      'Du kannst in der App nur synchronisierte Transaktionen bearbeiten.';

  @override
  String get transactionEditCategoryHelper => 'Wähl eine andere Kategorie';

  @override
  String get transactionEditMerchantHelper => 'Wähl einen anderen Händler';

  @override
  String get transactionFormSessionExpired =>
      'Sitzung abgelaufen. Melde dich erneut an.';

  @override
  String get transactionFormAmountRequiredPrompt => 'Gib einen Betrag ein';

  @override
  String get transactionFormAmountInvalidNumber => 'Gib eine gültige Zahl ein';

  @override
  String get transactionFormAmountTooSmall =>
      'Der Betrag muss größer als 0 sein';

  @override
  String get transactionFormCreateSuccessOnline => 'Transaktion erstellt';

  @override
  String get transactionFormCreateSuccessOffline =>
      'Transaktion gespeichert (wird synchronisiert, sobald du online bist)';

  @override
  String get transactionFormCreateFailed =>
      'Transaktion konnte nicht erstellt werden';

  @override
  String transactionFormGenericError(String error) {
    return 'Fehler: $error';
  }

  @override
  String get transactionFormLess => 'Weniger';

  @override
  String get transactionFormMore => 'Mehr';

  @override
  String get transactionFormDateHelper => 'Optional (Standard: heute)';

  @override
  String get transactionFormNameHelper => 'Optional (Standard: SureApp)';

  @override
  String get transactionFormCategoryLoading => 'Kategorien werden geladen …';

  @override
  String get transactionFormCategoryHelper => 'Optional';

  @override
  String get transactionFormNoCategory => 'Keine Kategorie';

  @override
  String get transactionFormCreateButton => 'Transaktion erstellen';

  @override
  String get transactionFormAmountHelper => 'Erforderlich';

  @override
  String get logViewerClearConfirm =>
      'Möchtest du wirklich alle Protokolle leeren?';

  @override
  String get logViewerClear => 'Leeren';

  @override
  String get chatConversationEditTitle => 'Titel bearbeiten';

  @override
  String get chatConversationTitleLabel => 'Chat-Titel';

  @override
  String get chatConversationRefreshTooltip => 'Aktualisieren';

  @override
  String get chatConversationLoadError => 'Chat konnte nicht geladen werden';

  @override
  String get navEnableAiChatTitle => 'KI-Chat einschalten?';

  @override
  String get navEnableAiChatContent =>
      'Der KI-Chat ist in deinen Kontoeinstellungen derzeit ausgeschaltet. Möchtest du ihn jetzt einschalten?';

  @override
  String get navEnableAiChatNotNow => 'Nicht jetzt';

  @override
  String get navEnableAiChatConfirm => 'KI einschalten';

  @override
  String get navEnableAiChatFailed =>
      'Die KI lässt sich gerade nicht einschalten.';

  @override
  String get transactionsListEditTooltip => 'Transaktion bearbeiten';

  @override
  String get connectivitySignInToSync =>
      'Melde dich an, um Transaktionen zu synchronisieren';

  @override
  String get connectivitySyncSuccess => 'Transaktionen synchronisiert';

  @override
  String get connectivitySyncFailed =>
      'Transaktionen konnten nicht synchronisiert werden. Versuch es noch einmal.';

  @override
  String get connectivityAuthFailed =>
      'Anmeldung nicht möglich. Versuch es noch einmal.';

  @override
  String ssoOnboardingSignedInAs(String email) {
    return 'Angemeldet als $email';
  }

  @override
  String get ssoOnboardingGoogleVerified => 'Google-Konto bestätigt';

  @override
  String get ssoOnboardingLinkCredentialsNote =>
      'Gib die Zugangsdaten deines bestehenden Kontos ein, um es mit der Google-Anmeldung zu verknüpfen.';

  @override
  String get ssoOnboardingPendingInvitationNote =>
      'Du hast eine offene Einladung. Nimm sie an, um einem bestehenden Haushalt beizutreten.';

  @override
  String get ssoOnboardingCreateIdentityNote =>
      'Erstelle mit deiner Google-Identität ein neues Konto.';

  @override
  String get ssoOnboardingFirstNameRequired => 'Gib deinen Vornamen ein';

  @override
  String get ssoOnboardingLastNameRequired => 'Gib deinen Nachnamen ein';

  @override
  String get backendConfigTimeout =>
      'Zeitüberschreitung bei der Verbindung. Prüf die URL und versuch es noch einmal.';

  @override
  String get backendConfigSuccess => 'Verbindung erfolgreich!';

  @override
  String backendConfigServerError(int code) {
    return 'Der Server hat mit Status $code geantwortet. Prüf, ob das ein Sure-Server ist.';
  }

  @override
  String backendConfigConnectionFailed(String error) {
    return 'Verbindung fehlgeschlagen: $error';
  }

  @override
  String backendConfigSaveFailed(String error) {
    return 'URL konnte nicht gespeichert werden: $error';
  }

  @override
  String get backendConfigUrlRequired => 'Gib eine Server-URL ein';

  @override
  String get backendConfigUrlScheme =>
      'Die URL muss mit http:// oder https:// beginnen';

  @override
  String get backendConfigUrlInvalid => 'Gib eine gültige URL ein';

  @override
  String get backendConfigHeadersHelp =>
      'Die App sendet diese Header mit API-Anfragen. SSO-Seiten im externen Browser erhalten sie möglicherweise nicht.';

  @override
  String get recentTransactionsUnknownAccount => 'Unbekanntes Konto';

  @override
  String get accountDetailUnavailable =>
      'Kontodetails sind vorübergehend nicht verfügbar';

  @override
  String chatListMinutesAgo(int minutes) {
    return 'vor $minutes Min.';
  }

  @override
  String chatListHoursAgo(int hours) {
    return 'vor $hours Std.';
  }

  @override
  String chatListDaysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'vor $days Tagen',
      one: 'vor $days Tag',
    );
    return '$_temp0';
  }

  @override
  String get chatConversationStartFailed =>
      'Die Unterhaltung konnte nicht gestartet werden. Versuch es noch einmal.';

  @override
  String get moreBudgets => 'Budgets';

  @override
  String get moreBudgetsSubtitle =>
      'Geplante und tatsächliche Ausgaben je Kategorie';

  @override
  String get budgetsTitle => 'Budgets';

  @override
  String get budgetsPreviousMonth => 'Vorheriger Monat';

  @override
  String get budgetsNextMonth => 'Nächster Monat';

  @override
  String get budgetsBudgeted => 'Budgetiert';

  @override
  String get budgetsActual => 'Ist';

  @override
  String get budgetsRemaining => 'Verbleibend';

  @override
  String get budgetsIncome => 'Einnahmen';

  @override
  String budgetsExpectedIncome(String amount) {
    return 'Erwartet $amount';
  }

  @override
  String budgetsOfAmount(String amount) {
    return 'von $amount';
  }

  @override
  String budgetsAmountLeft(String amount) {
    return '$amount übrig';
  }

  @override
  String budgetsOverBy(String amount) {
    return '$amount drüber';
  }

  @override
  String budgetsRolledOver(String amount) {
    return '+$amount übertragen';
  }

  @override
  String get budgetsSharedBudget => 'Gemeinsames Budget';

  @override
  String get budgetsNoLimit => 'Kein Budget';

  @override
  String get budgetsCategoriesTitle => 'Kategorien';

  @override
  String budgetsFilterOverBudget(int count) {
    return 'Über Budget ($count)';
  }

  @override
  String get budgetsOverBudget => 'Über Budget';

  @override
  String get budgetsNearLimit => 'Nahe am Limit';

  @override
  String budgetsBudgetNumber(int number) {
    return 'Budget $number';
  }

  @override
  String budgetsNoBudgetTitle(String month) {
    return 'Kein Budget für $month';
  }

  @override
  String get budgetsNoBudgetMessage =>
      'Budgets legst du in Sure im Web an. Öffne dort „Budgets“, um eines für diesen Monat einzurichten.';

  @override
  String get budgetsNotSetUpMessage =>
      'Für diesen Monat sind noch keine Ausgabenlimits festgelegt. Richte sie in Sure im Web ein.';

  @override
  String get budgetsNoCategories =>
      'In diesem Monat gibt es keine budgetierten Kategorien oder Ausgaben.';

  @override
  String get budgetsOfflineTitle => 'Du bist offline';

  @override
  String get budgetsOfflineMessage =>
      'Stell eine Internetverbindung her, um das Budget dieses Monats zu laden.';

  @override
  String get budgetsOfflineCached => 'Offline, zuletzt geladene Zahlen.';

  @override
  String get budgetsRefreshFailed =>
      'Aktualisieren fehlgeschlagen. Du siehst die zuletzt geladenen Zahlen.';

  @override
  String get budgetsLoadFailed => 'Budgets konnten nicht geladen werden';

  @override
  String get budgetsSessionExpired =>
      'Deine Sitzung ist abgelaufen. Melde dich erneut an.';

  @override
  String budgetCategoryTransactionsEmpty(String month) {
    return 'Keine Transaktionen in dieser Kategorie für $month.';
  }

  @override
  String get budgetCategoryTransactionsLoadMore => 'Mehr laden';

  @override
  String get budgetCategoryTransactionsLoadFailed =>
      'Transaktionen konnten nicht geladen werden';

  @override
  String get moreCashFlow => 'Cashflow';

  @override
  String get moreCashFlowSubtitle =>
      'Einnahmen, Ausgaben und Ersparnis je Kategorie';

  @override
  String get cashFlowTitle => 'Cashflow';

  @override
  String get cashFlowPeriodCurrentMonth => 'Dieser Monat';

  @override
  String get cashFlowPeriodLastMonth => 'Letzter Monat';

  @override
  String get cashFlowPeriodLast30Days => 'Letzte 30 Tage';

  @override
  String get cashFlowPeriodLast90Days => 'Letzte 90 Tage';

  @override
  String get cashFlowPeriodCurrentYear => 'Seit Jahresbeginn';

  @override
  String get cashFlowPeriodLast365Days => 'Letzte 365 Tage';

  @override
  String get cashFlowIncome => 'Einnahmen';

  @override
  String get cashFlowExpenses => 'Ausgaben';

  @override
  String get cashFlowNetSavings => 'Nettoersparnis';

  @override
  String cashFlowSavingsRate(String rate) {
    return '$rate Sparquote';
  }

  @override
  String get cashFlowExpensesByCategory => 'Ausgaben nach Kategorie';

  @override
  String get cashFlowIncomeByCategory => 'Einnahmen nach Kategorie';

  @override
  String cashFlowShareOfExpenses(String percent) {
    return '$percent der Ausgaben';
  }

  @override
  String cashFlowShareOfIncome(String percent) {
    return '$percent der Einnahmen';
  }

  @override
  String get cashFlowEmpty =>
      'Keine Einnahmen oder Ausgaben in diesem Zeitraum';

  @override
  String get cashFlowEmptySubtitle =>
      'Wähl einen anderen Zeitraum oder zieh zum Aktualisieren nach unten.';

  @override
  String get cashFlowNoExpenses => 'Keine Ausgaben in diesem Zeitraum';

  @override
  String get cashFlowNoIncome => 'Keine Einnahmen in diesem Zeitraum';

  @override
  String get cashFlowLoadFailed => 'Cashflow konnte nicht geladen werden';

  @override
  String get cashFlowOffline =>
      'Du bist offline. Den Cashflow berechnet dein Sure-Server, deshalb ist eine Verbindung nötig.';

  @override
  String get cashFlowOutdated => 'Veraltet';

  @override
  String get cashFlowTransactionsEmpty =>
      'Keine Transaktionen in diesem Zeitraum';

  @override
  String get cashFlowTransactionsLoadFailed =>
      'Transaktionen konnten nicht geladen werden';

  @override
  String get splitBadge => 'Aufgeteilt';

  @override
  String get splitSectionTitle => 'Aufgeteilte Einträge';

  @override
  String get splitSectionDescription =>
      'Diese Transaktion wurde in die folgenden Einträge aufgeteilt.';

  @override
  String get splitChildTitle => 'Teil einer Aufteilung';

  @override
  String get splitChildDescription =>
      'Dieser Eintrag ist Teil einer aufgeteilten Transaktion. Bearbeite die Aufteilung, um ihn zu ändern.';

  @override
  String get splitChildEditLocked =>
      'Aufgeteilte Einträge lassen sich nicht direkt bearbeiten. Nutze unten „Aufteilung bearbeiten“.';

  @override
  String get splitStatusUnknownLocked =>
      'Es wird geprüft, ob diese Transaktion aufgeteilt ist. Bis dahin bleiben die Felder gesperrt.';

  @override
  String get splitUncategorized => '(nicht kategorisiert)';

  @override
  String get splitTransactionButton => 'Transaktion aufteilen';

  @override
  String get splitTransactionDescription =>
      'Teil diese Transaktion in mehrere Einträge mit eigenen Kategorien und Beträgen auf.';

  @override
  String get splitEditButton => 'Aufteilung bearbeiten';

  @override
  String get splitUnsplitButton => 'Aufteilung aufheben';

  @override
  String get splitUnsplitTitle => 'Aufteilung aufheben';

  @override
  String get splitUnsplitConfirm =>
      'Dadurch werden alle aufgeteilten Einträge entfernt und die ursprüngliche Transaktion wiederhergestellt.';

  @override
  String get splitUnsplitSuccess => 'Aufteilung der Transaktion aufgehoben';

  @override
  String get splitUnsplitFailed =>
      'Die Aufteilung konnte nicht aufgehoben werden';

  @override
  String get splitOfflineNotice =>
      'Stell eine Internetverbindung her, um die Aufteilung zu laden oder zu bearbeiten.';

  @override
  String get splitLoadFailed => 'Die Aufteilung konnte nicht geladen werden.';

  @override
  String get splitEditorNewTitle => 'Transaktion aufteilen';

  @override
  String get splitEditorEditTitle => 'Aufteilung bearbeiten';

  @override
  String get splitEditorOriginalAmount => 'Ursprünglicher Betrag';

  @override
  String splitEditorRowLabel(int number) {
    return 'Aufteilung #$number';
  }

  @override
  String get splitEditorNameLabel => 'Name';

  @override
  String get splitEditorNamePlaceholder => 'Name der Aufteilung';

  @override
  String get splitEditorNameRequired => 'Gib einen Namen ein';

  @override
  String get splitEditorAmountLabel => 'Betrag';

  @override
  String get splitEditorAmountHelper =>
      'Gib Beträge in derselben Richtung wie bei der ursprünglichen Transaktion ein. Ein Minuszeichen steht für einen Teil in der Gegenrichtung.';

  @override
  String get splitEditorAmountRequired => 'Gib einen Betrag ein';

  @override
  String get splitEditorAmountInvalid => 'Gib einen gültigen Betrag ein';

  @override
  String get splitEditorAmountZero => 'Der Betrag darf nicht null sein';

  @override
  String splitEditorAmountTooPrecise(int decimals) {
    return 'Gib höchstens $decimals Nachkommastellen ein';
  }

  @override
  String get splitEditorCategoryLabel => 'Kategorie';

  @override
  String get splitEditorAddRow => 'Aufteilung hinzufügen';

  @override
  String get splitEditorRemoveRow => 'Aufteilung entfernen';

  @override
  String get splitEditorRemaining => 'Verbleibend';

  @override
  String get splitEditorAmountsMustMatch =>
      'Die Teilbeträge müssen dem ursprünglichen Transaktionsbetrag entsprechen.';

  @override
  String get splitEditorSubmitNew => 'Transaktion aufteilen';

  @override
  String get splitEditorSubmitEdit => 'Aufteilung aktualisieren';

  @override
  String get splitEditorSaved => 'Transaktion aufgeteilt';

  @override
  String get splitEditorUpdated => 'Aufteilung aktualisiert';

  @override
  String get splitEditorSaveFailed =>
      'Die Aufteilung konnte nicht gespeichert werden';

  @override
  String get splitEditorOffline =>
      'Du bist offline. Aufteilungen lassen sich nur mit Verbindung speichern.';

  @override
  String get transactionsListSplitDeleteBlocked =>
      'Heb die Aufteilung dieser Transaktion auf, bevor du sie löschst.';

  @override
  String get transactionsListSplitStatusUnknown =>
      'Es ließ sich nicht prüfen, ob diese Transaktion aufgeteilt ist. Versuch es noch einmal.';
}
