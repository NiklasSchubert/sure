import 'package:flutter/widgets.dart';

import 'upstream_texts.dart';

/// A category as reads name it. The server makes up a few that no family has;
/// all others carry the name the family gave them.
String serverCategoryName(BuildContext context, String name) {
  final isGerman = Localizations.maybeLocaleOf(context)?.languageCode == 'de';
  return isGerman ? serverCategoriesInGerman[name] ?? name : name;
}

/// A message the server words in English only. Others stay as they are.
String? serverMessage(Locale locale, String? message) {
  if (message == null || locale.languageCode != 'de') return message;
  if (message.startsWith(_missingPermission)) return 'Für diese Änderung fehlt dir die Berechtigung';
  // Behind the name of the field, in the language of the answer
  if (message.endsWith(wrongPictureType)) return 'Wähl ein Bild im Format JPEG oder PNG';
  return findText(serverMessagesInGerman, message) ?? message;
}

@visibleForTesting
const wrongPictureType = 'must be a JPEG or PNG';

const _missingPermission = 'You do not have permission to ';

@visibleForTesting
const serverCategoriesInGerman = {
  'Uncategorized': 'Nicht kategorisiert',
  'Other Investments': 'Sonstige Anlagen',
};

/// `#` stands for a number.
@visibleForTesting
const serverMessagesInGerman = {
  // Any request
  'The requested resource was not found': 'Das gibt es nicht mehr',
  'Account not found': 'Dieses Konto gibt es nicht mehr',
  'You do not have write access to this account': 'Du hast keinen Schreibzugriff auf dieses Konto',
  'Guests cannot modify family configuration': 'Gäste können Familieneinstellungen nicht ändern',

  // Settings
  'This is your address already': 'Das ist bereits deine Adresse',
  'This connection can only sync from the web page':
      'Diese Verbindung lässt sich nur in der Web-App synchronisieren',

  // Imports
  'File is too large. Maximum size is #MB.': 'Die Datei ist zu groß. Erlaubt sind höchstens # MB.',
  'Statement could not be stored': 'Der Kontoauszug konnte nicht gespeichert werden',
  'The background worker was interrupted before this finished. Imported data was rolled back — you can safely try again.':
      'Der Hintergrundprozess wurde unterbrochen, bevor das hier fertig war. Die importierten Daten wurden zurückgenommen, du kannst es gefahrlos erneut versuchen.',
  'Marked as failed after the background job was presumed lost. The imported data was rolled back — you can safely try again.':
      'Als fehlgeschlagen markiert, nachdem der Hintergrundjob als verloren galt. Die importierten Daten wurden zurückgenommen, du kannst es gefahrlos erneut versuchen.',

  // Rules
  'Conditions or actions include one the rule does not have':
      'Die Regel wurde inzwischen geändert. Öffne sie neu.',

  // Transfers
  'The two transactions cannot form a transfer: they need opposite, matching amounts in different accounts of the same family, at most # days apart.':
      'Die beiden Transaktionen ergeben keine Überweisung: Sie brauchen passende, entgegengesetzte Beträge in verschiedenen Konten derselben Familie und dürfen höchstens # Tage auseinanderliegen.',
  "The target account must differ from the transaction's account.":
      'Das Zielkonto muss ein anderes sein als das der Transaktion.',
  'The target account must belong to the same family.':
      'Das Zielkonto muss zur selben Familie gehören.',
  'Split transactions cannot be matched as transfers.':
      'Aufgeteilte Transaktionen lassen sich nicht als Überweisung zuordnen.',
  'Excluded transactions cannot be matched as transfers.':
      'Ausgeschlossene Transaktionen lassen sich nicht als Überweisung zuordnen.',
  'The transaction is already part of a transfer.':
      'Die Transaktion gehört bereits zu einer Überweisung.',
  'Counterpart transaction not found': 'Die Transaktion der Gegenseite gibt es nicht mehr',
  'Only a pending transfer can be confirmed or rejected':
      'Nur eine offene Zuordnung lässt sich bestätigen oder ablehnen',
  'A transfer needs two different accounts': 'Eine Überweisung braucht zwei verschiedene Konten',
  'amount (after applying exchange_rate) is out of range':
      'Der umgerechnete Betrag ist zu groß',
  'tag_ids includes a tag that does not exist': 'Einen der Tags gibt es nicht mehr',
  'Unknown tag id': 'Einen der Tags gibt es nicht mehr',
  'Unknown category id': 'Diese Kategorie gibt es nicht mehr',
  'Unknown merchant id': 'Diesen Händler gibt es nicht mehr',
  'This transfer has no category': 'Diese Überweisung hat keine Kategorie',
  'Only a confirmed transfer into an investment account can be an investment contribution':
      'Nur eine bestätigte Überweisung auf ein Anlagekonto kann als Investition zählen',
  'The transfer could not be removed': 'Die Überweisung konnte nicht entfernt werden',
};
