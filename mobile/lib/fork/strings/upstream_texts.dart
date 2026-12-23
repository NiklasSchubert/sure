import 'package:flutter/widgets.dart';

/// Upstream's hard-coded [english] text in the app's language. A text without
/// a translation stays as it is, as do messages the server wrote.
String translated(BuildContext context, String english) =>
    translatedTo(Localizations.maybeLocaleOf(context), english);

String translatedTo(Locale? locale, String english) {
  for (final MapEntry(key: prefix, value: withoutDetail) in _textsWithDetail.entries) {
    if (english.startsWith(prefix)) return translatedTo(locale, withoutDetail);
  }
  if (locale?.languageCode != 'de') return english;

  return findText(upstreamTextsInGerman, english) ?? english;
}

/// The text for [english] in [texts], where `#` stands for a number.
String? findText(Map<String, String> texts, String english) {
  final exact = texts[english];
  if (exact != null) return exact;

  final number = _number.stringMatch(english);
  if (number == null) return null;
  return texts[english.replaceFirst(number, '#')]?.replaceFirst('#', number);
}

final _number = RegExp(r'\d+');

/// Beginnings of texts that are or go on with an exception, a code or a raw
/// answer, and what people get to read instead.
const _textsWithDetail = {
  'Network error: ': networkErrorText,
  'Failed to delete transaction: ': 'Failed to delete transaction',
  'unauthorized': 'Session expired. Please login again.',
};

/// What upstream says when the server cannot be reached.
const networkErrorText =
    'Network error. Please check your internet connection and try again.';

/// `#` stands for a number.
@visibleForTesting
const upstreamTextsInGerman = {
  // Dashboard and accounts
  'Net Worth': 'Nettovermögen',
  'Outdated': 'Veraltet',
  'Assets': 'Vermögen',
  'Liabilities': 'Schulden',
  'Transactions': 'Transaktionen',
  'Toggle privacy': 'Beträge ein- oder ausblenden',
  'Bank Account': 'Bankkonto',
  'Credit Card': 'Kreditkarte',
  'Investment': 'Investment',
  'Loan': 'Darlehen',
  'Property': 'Immobilie',
  'Vehicle': 'Fahrzeug',
  'Crypto': 'Krypto',
  'Other Asset': 'Sonstiges Vermögen',
  'Other Liability': 'Sonstige Verbindlichkeit',

  // Widgets
  'Thinking': 'Denkt nach',
  'loading': 'wird geladen',
  'Pending': 'Ausstehend',
  'Transaction pending sync': 'Transaktion noch nicht synchronisiert',
  'Deleting': 'Wird gelöscht',
  'Transaction pending deletion': 'Transaktion wird noch gelöscht',
  'Failed': 'Fehlgeschlagen',
  'Sync failed': 'Synchronisierung fehlgeschlagen',

  // Update dialog
  'Update available': 'Update verfügbar',
  '{{appName}} {{currentAppStoreVersion}} is now available — '
      'you have {{currentInstalledVersion}}.\n\n'
      "What's new? Check the store for release notes.":
      '{{appName}} {{currentAppStoreVersion}} ist verfügbar, '
      'du hast {{currentInstalledVersion}}.\n\n'
      'Was neu ist, steht in den Versionshinweisen im Store.',
  'Update now': 'Jetzt aktualisieren',
  'Later': 'Später',

  // Proxy headers
  'Header name is required': 'Gib einen Header-Namen ein',
  'Use a valid HTTP header name': 'Gib einen gültigen HTTP-Header-Namen ein',
  'This header is managed by the app': 'Diesen Header verwaltet die App',
  'Header value is required': 'Gib einen Header-Wert ein',
  'Header value contains control characters': 'Der Header-Wert enthält Steuerzeichen',

  // Connection
  'Something went wrong. Please try again.': 'Etwas ist schiefgelaufen. Versuch es noch einmal.',
  'An unexpected error occurred': 'Ein unerwarteter Fehler ist aufgetreten',
  'Network error': 'Netzwerkfehler. Prüf deine Internetverbindung und versuch es noch einmal.',
  'Network unavailable': 'Keine Netzwerkverbindung',
  'Request timed out': 'Zeitüberschreitung bei der Anfrage',
  'Invalid response from server': 'Ungültige Antwort vom Server',
  'Unable to connect. Please check your network and try again.':
      'Keine Verbindung möglich. Prüf dein Netzwerk und versuch es noch einmal.',
  'You are offline. Please connect to the internet to load accounts.':
      'Du bist offline. Stell eine Internetverbindung her, um Konten zu laden.',
  'Network error. Please check your internet connection and try again.':
      'Netzwerkfehler. Prüf deine Internetverbindung und versuch es noch einmal.',
  'Request timed out. Please check your connection and try again.':
      'Zeitüberschreitung bei der Anfrage. Prüf deine Verbindung und versuch es noch einmal.',
  'Server response error. Please try again later.':
      'Fehlerhafte Antwort vom Server. Versuch es später noch einmal.',
  'Secure connection error. Please check your internet connection and try again.':
      'Keine sichere Verbindung möglich. Prüf deine Internetverbindung und versuch es noch einmal.',

  // Signing in
  'Login failed': 'Anmeldung fehlgeschlagen',
  'Login failed (status #)': 'Anmeldung fehlgeschlagen (Status #)',
  'Signup failed': 'Registrierung fehlgeschlagen',
  'Invalid API key': 'Ungültiger API-Schlüssel',
  'Invalid authentication code. Please try again.':
      'Ungültiger Bestätigungscode. Versuch es noch einmal.',
  'Session expired. Please login again.': 'Sitzung abgelaufen. Melde dich erneut an.',
  'Unable to open browser for sign-in.':
      'Der Browser konnte für die Anmeldung nicht geöffnet werden.',
  'Unable to start sign-in. Please try again.':
      'Die Anmeldung konnte nicht gestartet werden. Versuch es noch einmal.',
  'Sign-in failed. Please try again.': 'Anmeldung fehlgeschlagen. Versuch es noch einmal.',
  'No pending SSO session. Please try signing in again.':
      'Keine offene SSO-Anmeldung. Melde dich noch einmal an.',
  'Failed to link account. Please try again.':
      'Das Konto konnte nicht verknüpft werden. Versuch es noch einmal.',
  'Failed to create account. Please try again.':
      'Das Konto konnte nicht erstellt werden. Versuch es noch einmal.',
  'SSO login failed': 'SSO-Anmeldung fehlgeschlagen',
  'Invalid SSO callback response': 'Ungültige Antwort der SSO-Anmeldung',
  'Token refresh failed': 'Die Sitzung konnte nicht verlängert werden',
  'Token exchange failed': 'Die Anmeldung konnte nicht abgeschlossen werden',
  'Failed to exchange authorization code': 'Die Anmeldung konnte nicht abgeschlossen werden',
  'Account linking failed': 'Das Konto konnte nicht verknüpft werden',
  'Failed to link account': 'Das Konto konnte nicht verknüpft werden',
  'Account creation failed': 'Das Konto konnte nicht erstellt werden',
  'Failed to create account': 'Das Konto konnte nicht erstellt werden',
  'Failed to enable AI': 'Die KI konnte nicht eingeschaltet werden',

  // What the server's sign-in answers without a translation of its own
  'Invalid email or password': 'Ungültige E-Mail-Adresse oder falsches Passwort',
  'This account has been deactivated. Please contact an administrator.':
      'Dieses Benutzerkonto wurde deaktiviert. Wende dich an einen Administrator.',
  'Local login is disabled. Please use SSO.':
      'Die Anmeldung mit Passwort ist deaktiviert. Nutze SSO.',
  'Linking code is invalid or expired': 'Der Verknüpfungscode ist ungültig oder abgelaufen',
  'MFA users should sign in with email and password':
      'Mit Zwei-Faktor-Authentifizierung meldest du dich mit E-Mail-Adresse und Passwort an',
  'SSO account creation is disabled. Please contact an administrator.':
      'Neue Konten über SSO sind deaktiviert. Wende dich an einen Administrator.',
  'AI is not available for your account': 'KI ist für dein Benutzerkonto nicht verfügbar',

  // Loading and saving
  'Failed to fetch accounts': 'Konten konnten nicht geladen werden',
  'Too many account pages to load (#)': 'Zu viele Seiten mit Konten (#)',
  'Failed to reset account': 'Das Benutzerkonto konnte nicht zurückgesetzt werden',
  'Failed to delete account': 'Das Benutzerkonto konnte nicht gelöscht werden',
  'Failed to load categories': 'Kategorien konnten nicht geladen werden',
  'Failed to fetch categories': 'Kategorien konnten nicht geladen werden',
  'Failed to load merchants': 'Händler konnten nicht geladen werden',
  'Failed to fetch merchants': 'Händler konnten nicht geladen werden',
  'Failed to fetch tags': 'Tags konnten nicht geladen werden',
  'Failed to load tags': 'Tags konnten nicht geladen werden',
  'Failed to fetch transactions': 'Transaktionen konnten nicht geladen werden',
  'Failed to fetch transaction': 'Transaktion konnte nicht geladen werden',
  'Failed to create transaction': 'Transaktion konnte nicht erstellt werden',
  'Failed to update transaction': 'Transaktion konnte nicht aktualisiert werden',
  'Failed to delete transaction': 'Transaktion konnte nicht gelöscht werden',
  'Failed to delete transactions': 'Transaktionen konnten nicht gelöscht werden',
  'Failed to delete # transactions': '# Transaktionen konnten nicht gelöscht werden',
  'Failed to undo transaction': 'Die Transaktion konnte nicht zurückgenommen werden',
  'Failed to upload transaction. It will sync when online.':
      'Transaktion konnte nicht hochgeladen werden. Sie wird synchronisiert, sobald du online bist.',
  'No fields to update': 'Es gibt nichts zu ändern',
  'Cannot sync while offline': 'Offline ist keine Synchronisierung möglich',
  'Failed to sync from server': 'Die Synchronisierung mit dem Server ist fehlgeschlagen',
  'Failed to sync accounts': 'Die Konten konnten nicht synchronisiert werden',
  'Only synced transactions can be edited from mobile.':
      'Du kannst in der App nur synchronisierte Transaktionen bearbeiten.',
  'Connect to the internet before editing synced transactions.':
      'Stell eine Internetverbindung her, bevor du synchronisierte Transaktionen bearbeitest.',
  'Failed to load split': 'Die Aufteilung konnte nicht geladen werden',
  'Failed to split transaction': 'Transaktion konnte nicht aufgeteilt werden',
  'Failed to update split': 'Die Aufteilung konnte nicht aktualisiert werden',
  'Failed to unsplit transaction': 'Die Aufteilung konnte nicht aufgehoben werden',
  'Failed to load budget': 'Das Budget konnte nicht geladen werden',
  'Failed to load budget category': 'Die Budgetkategorie konnte nicht geladen werden',
  'Failed to load cash flow': 'Cashflow konnte nicht geladen werden',
  'Unable to load cash flow. Please try again later.':
      'Cashflow konnte nicht geladen werden. Versuch es später noch einmal.',
  'Unexpected cash flow response': 'Unerwartete Antwort zum Cashflow',
  'Failed to load family settings': 'Die Familieneinstellungen konnten nicht geladen werden',
  'Failed to fetch balance sheet': 'Das Nettovermögen konnte nicht geladen werden',
  'Unable to load balance sheet. Please try again later.':
      'Das Nettovermögen konnte nicht geladen werden. Versuch es später noch einmal.',
  'Unable to load account details. Please try again later.':
      'Kontodetails konnten nicht geladen werden. Versuch es später noch einmal.',
  'Unable to load balance history. Please try again later.':
      'Der Kontostandsverlauf konnte nicht geladen werden. Versuch es später noch einmal.',
  'Unable to load holdings. Please try again later.':
      'Die Bestände konnten nicht geladen werden. Versuch es später noch einmal.',

  // Assistant
  'Failed to fetch chats': 'Chats konnten nicht geladen werden',
  'Failed to fetch chat': 'Chat konnte nicht geladen werden',
  'Failed to create chat': 'Chat konnte nicht erstellt werden',
  'Failed to update chat': 'Chat konnte nicht aktualisiert werden',
  'Failed to delete chat': 'Chat konnte nicht gelöscht werden',
  'Failed to delete chats': 'Chats konnten nicht gelöscht werden',
  'Failed to send message': 'Nachricht konnte nicht gesendet werden',
  'Failed to retry message': 'Nachricht konnte nicht erneut gesendet werden',
  'The assistant took too long to respond. Please try again.':
      'Der Assistent hat zu lange für eine Antwort gebraucht. Versuch es noch einmal.',
};
