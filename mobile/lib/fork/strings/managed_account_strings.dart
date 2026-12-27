import '../api/fork_api_client.dart';
import 'account_entry_strings.dart';

class ManagedAccountStrings extends AccountEntryStrings {
  const ManagedAccountStrings(super.locale);
  ManagedAccountStrings.of(super.context) : super.of();

  String get addAccount => text(en: 'Add account', de: 'Konto hinzufügen');
  String get chooseType => text(
        en: 'What would you like to add?',
        de: 'Was möchtest du hinzufügen?',
      );
  String get assets => text(en: 'Assets', de: 'Vermögen');
  String get debts => text(en: 'Debts', de: 'Schulden');
  String get accounts => text(en: 'Accounts', de: 'Konten');
  String get manageAccounts => text(en: 'Manage accounts', de: 'Konten verwalten');
  String get manageAccount => text(en: 'Manage account', de: 'Konto verwalten');
  String get editAccount => text(en: 'Edit account', de: 'Konto bearbeiten');
  String get orderHint => text(
        en: 'Drag accounts by their handle to reorder them. Tap one for everything else.',
        de: 'Zieh Konten am Griff an ihre Stelle. Tippe auf eines für alles andere.',
      );
  String get ownOrderQuestion => text(
        en: 'Use your own order?',
        de: 'Eigene Reihenfolge verwenden?',
      );
  String get ownOrderExplanation => text(
        en: 'Your accounts are sorted automatically so far. Your own order also replaces that '
            'setting on the web. You can change it back in the settings under Display and '
            'preferences.',
        de: 'Bisher werden deine Konten automatisch sortiert. Deine eigene Reihenfolge ersetzt '
            'diese Einstellung auch im Web. Ändern kannst du sie wieder in den Einstellungen '
            'unter „Anzeige und Funktionen“.',
      );
  String get useOwnOrder => text(en: 'Use my order', de: 'Meine verwenden');
  String get noAccounts => text(en: 'No accounts yet', de: 'Noch keine Konten vorhanden');
  String get noAccountsHint => text(
        en: 'Add an account to see it here.',
        de: 'Füge ein Konto hinzu, um es hier zu sehen.',
      );
  String get orderNotSaved => text(
        en: 'The order could not be saved',
        de: 'Die Reihenfolge konnte nicht gespeichert werden',
      );
  String get disabled => text(en: 'Disabled', de: 'Deaktiviert');
  String get setupIncomplete => text(
        en: 'Setup not completed',
        de: 'Einrichtung nicht abgeschlossen',
      );
  String get defaultAccount => text(en: 'Default account', de: 'Standardkonto');
  String get excludedFromReports => text(en: 'Not in reports', de: 'Nicht in Berichten');
  String get name => text(en: 'Account name', de: 'Kontoname');
  String get nameMissing => text(en: 'Enter a name', de: 'Gib einen Namen ein');
  String get balance => text(en: 'Balance today', de: 'Kontostand heute');
  String get openingBalance => text(
        en: 'Balance on the opening date',
        de: 'Kontostand zum Eröffnungsdatum',
      );
  String get balanceMissing => text(en: 'Enter a balance', de: 'Gib einen Kontostand ein');
  String get currency => text(en: 'Currency', de: 'Währung');
  String get linkedBalance => text(
        en: 'Your bank connection sets the balance and the currency.',
        de: 'Kontostand und Währung kommen von deiner Bankverbindung.',
      );
  String get openingDate => text(en: 'Opening balance date', de: 'Eröffnungsdatum des Kontostands');
  String get subtype => text(en: 'Account type', de: 'Kontotyp');
  String get none => text(en: 'None', de: 'Keine');
  String get required => text(en: 'Fill in this field', de: 'Füll dieses Feld aus');
  String get additionalDetails => text(en: 'Additional details', de: 'Weitere Angaben');
  String get institutionName => text(en: 'Institution name', de: 'Name der Institution');
  String get institutionDomain => text(en: 'Institution domain', de: 'Domain der Institution');
  String get institutionDomainHint => text(
        en: "For example chase.com. Used to find the institution's icon.",
        de: 'Zum Beispiel commerzbank.de. Wird verwendet, um das Symbol der Institution zu finden.',
      );
  String get notesHint => text(
        en: 'Account numbers, IBAN and the like',
        de: 'Kontonummern, IBAN und Ähnliches',
      );
  String get excludeFromReports => text(
        en: 'Exclude from all reports',
        de: 'Aus allen Berichten ausschließen',
      );
  String get categoryMatcher => text(
        en: 'Enable category matcher',
        de: 'Kategoriezuordnung aktivieren',
      );
  String get categoryMatcherHint => text(
        en: "When enabled, the provider's suggested category is applied to imported transactions. "
            'Disable to leave new transactions uncategorized.',
        de: 'Ist die Option an, wird die vom Anbieter vorgeschlagene Kategorie auf importierte '
            'Transaktionen angewendet. Schalte sie aus, damit neue Transaktionen ohne Kategorie '
            'bleiben.',
      );
  String get costBasisMethod => text(en: 'Cost basis method', de: 'Methode für den Einstandspreis');
  String get costBasisMethodHint => text(
        en: 'How a sale is matched to the shares it came from. Changing it recalculates past '
            'realized gains and the average cost of what you hold.',
        de: 'Legt fest, welchen gekauften Anteilen ein Verkauf zugeordnet wird. Eine Änderung '
            'berechnet frühere realisierte Gewinne und den durchschnittlichen Einstandspreis '
            'deines Bestands neu.',
      );
  String get loanSubtype => text(en: 'Loan type', de: 'Kreditart');
  String get initialBalance => text(en: 'Original loan balance', de: 'Ursprünglicher Kreditbetrag');
  String get interestRate => text(en: 'Interest rate', de: 'Zinssatz');
  String get rateType => text(en: 'Rate type', de: 'Zinssatztyp');
  String get downPayment => text(en: 'Down payment', de: 'Anzahlung');
  String get startDate => text(en: 'Origination date', de: 'Auszahlungsdatum');
  String get startDateHint => text(
        en: 'When the loan was drawn down. Leave blank to use the opening balance date.',
        de: 'Wann der Kredit ausgezahlt wurde. Leer lassen, um das Eröffnungsdatum des Kontos zu '
            'verwenden.',
      );
  String get termMonths => text(en: 'Term (months)', de: 'Laufzeit (Monate)');
  String get dayCount => text(en: 'Interest basis', de: 'Zinsberechnungsmethode');
  String get dayCountHint => text(
        en: 'How your lender measures each period against a year. Actual/365 charges by the '
            'length of the month, 30/360 a flat twelfth.',
        de: 'Wie dein Kreditgeber jede Periode gegen ein Jahr misst. Taggenau/365 berechnet nach '
            'der Länge des Monats, 30/360 ein glattes Zwölftel.',
      );
  String get insuranceRate => text(en: 'Insurance rate', de: 'Versicherungssatz');
  String get insuranceRateType => text(en: 'Insurance type', de: 'Versicherungsart');
  String get insuranceHint => text(
        en: 'An annual rate, charged monthly alongside the repayment. Level term is charged on '
            'the original balance, decreasing on what is still owed.',
        de: 'Ein Jahressatz, der monatlich zusammen mit der Rate anfällt. Bei „Gleichbleibend“ '
            'wird er auf den ursprünglichen Kreditbetrag berechnet, bei „Fallend“ auf die '
            'Restschuld.',
      );
  String get principalOnly => text(
        en: 'Linked transfers are principal only',
        de: 'Verknüpfte Überweisungen enthalten nur die Tilgung',
      );
  String get principalOnlyHint => text(
        en: 'Turn this on when you transfer only the principal and record the interest separately.',
        de: 'Schalte das ein, wenn du nur die Tilgung überweist und die Zinsen separat erfasst.',
      );
  String get rateChanges => text(en: 'Rate changes', de: 'Zinsänderungen');
  String get rateChangesHint => text(
        en: 'Each row sets the rate that applies from its effective date until the next one.',
        de: 'Jede Zeile legt den Zinssatz fest, der ab ihrem Stichtag bis zum nächsten gilt.',
      );
  String get noRateChanges => text(
        en: 'No rate changes recorded. The loan runs at its interest rate above.',
        de: 'Keine Zinsänderungen erfasst. Der Kredit läuft mit dem oben angegebenen Zinssatz.',
      );
  String get effectiveDate => text(en: 'Effective date', de: 'Stichtag');
  String get addRateChange => text(en: 'Add rate change', de: 'Zinsänderung hinzufügen');
  String get removeRateChange => text(en: 'Remove rate change', de: 'Zinsänderung entfernen');
  String get availableCredit => text(en: 'Available credit', de: 'Verfügbarer Kreditrahmen');
  String get minimumPayment => text(en: 'Minimum payment', de: 'Mindestzahlung');
  String get apr => text(en: 'APR', de: 'Effektiver Jahreszins');
  String get expirationDate => text(en: 'Expiration date', de: 'Ablaufdatum');
  String get annualFee => text(en: 'Annual fee', de: 'Jahresgebühr');
  String get statementCloseDay => text(en: 'Statement closes on', de: 'Abrechnung schließt am');
  String get dueDay => text(en: 'Payment due day', de: 'Fälligkeitstag der Zahlung');
  String get statementCycleHint => text(
        en: 'The day of the month your statement closes and the day the payment is due. A linked '
            'card fills these in automatically and keeps what you set by hand.',
        de: 'Der Tag im Monat, an dem deine Abrechnung schließt, und der Tag, an dem die Zahlung '
            'fällig ist. Eine verbundene Karte füllt diese Felder automatisch aus und behält, was '
            'du von Hand gesetzt hast.',
      );
  String get balanceIsCredit => text(
        en: 'Balance is available credit',
        de: 'Saldo ist verfügbarer Kreditrahmen',
      );
  String get balanceIsCreditHint => text(
        en: "Enable if your bank reports this card's balance as remaining available credit "
            'instead of the amount owed.',
        de: 'Aktivier das, wenn deine Bank den Saldo dieser Karte als noch verfügbaren '
            'Kreditrahmen meldet statt als offenen Betrag.',
      );
  String get balanceSign => text(
        en: 'Meaning of the reported balance',
        de: 'Bedeutung des gemeldeten Saldos',
      );
  String get balanceSignHint => text(
        en: 'Use an override only when your provider reports an ambiguous sign.',
        de: 'Nutze eine Vorgabe nur, wenn dein Anbieter ein mehrdeutiges Vorzeichen meldet.',
      );
  String get balanceSignAuto => text(en: 'Automatic', de: 'Automatisch');
  String get balanceSignDebt => text(
        en: 'Debt (you owe the bank)',
        de: 'Schuld (du schuldest der Bank)',
      );
  String get balanceSignCredit => text(
        en: 'Credit (bank owes you)',
        de: 'Guthaben (die Bank schuldet dir)',
      );
  String get make => text(en: 'Make', de: 'Marke');
  String get model => text(en: 'Model', de: 'Modell');
  String get year => text(en: 'Year', de: 'Baujahr');
  String get mileage => text(en: 'Mileage', de: 'Kilometerstand');
  String get unit => text(en: 'Unit', de: 'Einheit');
  String get purchasePrice => text(en: 'Purchase price', de: 'Kaufpreis');
  String get purchaseDate => text(en: 'Purchase date', de: 'Kaufdatum');
  String get propertyType => text(en: 'Property type', de: 'Objektart');
  String get marketValue => text(en: 'Estimated market value', de: 'Geschätzter Marktwert');
  String get area => text(en: 'Area', de: 'Fläche');
  String get areaUnit => text(en: 'Area unit', de: 'Flächeneinheit');
  String get costTag => text(en: 'Cost tag', de: 'Kosten-Tag');
  String get noTag => text(en: 'None', de: 'Keiner');
  String get costTagHint => text(
        en: 'Transactions with this tag, such as notary fees and taxes, count towards the '
            "property's cost basis.",
        de: 'Transaktionen mit diesem Tag, etwa Notarkosten und Steuern, zählen zu den '
            'Anschaffungskosten der Immobilie.',
      );
  String get street => text(en: 'Street address', de: 'Straßenadresse');
  String get city => text(en: 'City', de: 'Stadt');
  String get region => text(en: 'State/Province', de: 'Bundesland');
  String get postalCode => text(en: 'ZIP/Postal code', de: 'Postleitzahl');
  String get country => text(en: 'Country', de: 'Land');
  String get taxTreatment => text(en: 'Tax treatment', de: 'Steuerbehandlung');
  String get taxTreatmentHint => text(
        en: 'Most cryptocurrency is held in taxable accounts. Select a different option if held '
            'in a tax-advantaged account.',
        de: 'Die meisten Kryptowährungen werden in versteuerten Konten gehalten. Wähl eine andere '
            'Option bei steuerbegünstigten Konten.',
      );
  String get setDefault => text(en: 'Set as default', de: 'Als Standard festlegen');
  String get removeDefault => text(en: 'Remove as default', de: 'Standard aufheben');
  String get includeInReports => text(en: 'Include in reports', de: 'In Berichte aufnehmen');
  String get enable => text(en: 'Enable account', de: 'Konto aktivieren');
  String get disable => text(en: 'Disable account', de: 'Konto deaktivieren');
  String get unlink => text(en: 'Unlink from provider', de: 'Von Provider trennen');
  String get unlinkQuestion => text(
        en: 'Unlink account from provider?',
        de: 'Konto vom Provider trennen?',
      );
  String get unlinkExplanation => text(
        en: 'The account becomes a manual account and no longer syncs, so you will need to add '
            'transactions and update balances yourself. Existing transactions and balances are '
            'kept.\n\nIn an Apple Wallet connection, all of its accounts are unlinked.',
        de: 'Das Konto wird danach manuell geführt und nicht mehr synchronisiert, du musst '
            'Buchungen und Salden also selbst pflegen. Bestehende Buchungen und Salden bleiben '
            'erhalten.\n\nBei einer Apple-Wallet-Verbindung werden alle ihre Konten getrennt.',
      );
  String get unlinkConfirm => text(en: 'Unlink', de: 'Trennen');
  String get deleteAccount => text(en: 'Delete account', de: 'Konto löschen');
  String get deleteExplanation => text(
        en: 'This also deletes all of its transactions and its value history, which changes your '
            'net worth. It cannot be restored.',
        de: 'Damit werden auch alle Transaktionen und der Wertverlauf gelöscht, was dein '
            'Nettovermögen verändert. Das Konto lässt sich nicht wiederherstellen.',
      );
  String get changesSaved => text(en: 'Account updated', de: 'Konto aktualisiert');
  String get reconcile => text(en: 'Reconciliation', de: 'Abgleich');
  String get reconcileExplanation => text(
        en: 'This changes the reconciliation status of every transaction in this account. '
            'Uploaded statements stay the same.',
        de: 'Damit änderst du den Abgleichsstatus jeder Transaktion dieses Kontos. Hochgeladene '
            'Kontoauszüge bleiben unverändert.',
      );
  String get sharing => text(en: 'Sharing', de: 'Freigabe');
  String get noMembers => text(
        en: 'There is nobody else in your household to share with',
        de: 'In deinem Haushalt gibt es niemanden zum Teilen',
      );
  String get permission => text(en: 'Permission', de: 'Berechtigung');
  String get notShared => text(en: 'Not shared', de: 'Nicht freigegeben');
  String get sharingSaved => text(
        en: 'Sharing settings updated',
        de: 'Freigabeeinstellungen aktualisiert',
      );
  String get includeInFinances => text(
        en: 'Include in my budgets & reports',
        de: 'In meine Budgets & Berichte einbeziehen',
      );
  String get includeInFinancesHint => text(
        en: 'Count this account in your net worth, budgets, and reports',
        de: 'Dieses Konto in deinem Nettovermögen, Budgets und Berichten berücksichtigen',
      );
  String get icon => text(en: 'Icon', de: 'Symbol');
  String get uploadIcon => text(en: 'Upload your own image', de: 'Eigenes Bild hochladen');
  String get uploadIconHint => text(
        en: 'PNG, JPEG, GIF, WebP or ICO, up to 1 MB',
        de: 'PNG, JPEG, GIF, WebP oder ICO, bis 1 MB',
      );
  String get removeIcon => text(en: 'Remove icon', de: 'Symbol entfernen');
  String get noIconsFound => text(
        en: 'No icons were found. Enter the domain of the institution in the account, or upload '
            'your own image.',
        de: 'Es wurden keine Symbole gefunden. Gib beim Konto die Domain der Institution ein oder '
            'lade ein eigenes Bild hoch.',
      );
  String get currentIcon => text(en: 'Current', de: 'Aktuell');
  String get wrongIconType => text(
        en: 'Choose a PNG, JPEG, GIF, WebP or ICO image',
        de: 'Wähl ein Bild im Format PNG, JPEG, GIF, WebP oder ICO',
      );
  String get iconTooLarge => text(
        en: 'The image is larger than 1 MB',
        de: 'Das Bild ist größer als 1 MB',
      );
  String get filesUnavailable => text(
        en: 'Your phone cannot choose files here',
        de: 'Auf deinem Gerät lassen sich hier keine Dateien auswählen',
      );
  String get fileUnreadable => text(
        en: 'The file could not be read',
        de: 'Die Datei konnte nicht gelesen werden',
      );

  String created(String name) => text(en: '"$name" created', de: '„$name“ erstellt');
  String deleteQuestion(String name) => text(en: 'Delete "$name"?', de: '„$name“ löschen?');
  String deleted(String name) => text(en: '"$name" deleted', de: '„$name“ gelöscht');
  String linkedTo(String provider) => text(
        en: 'Linked with $provider',
        de: 'Mit $provider verknüpft',
      );
  String owner(String name) => text(en: 'Owner: $name', de: 'Eigentümer: $name');
  String dayOfMonth(int day) => text(en: '$day', de: '$day.');
  String between(int least, int most) => text(
        en: 'Enter a number from $least to $most',
        de: 'Gib eine Zahl von $least bis $most ein',
      );
  String atLeast(int least) => text(
        en: 'Enter a whole number of at least $least',
        de: 'Gib eine ganze Zahl ab $least ein',
      );

  String permissionName(String permission) => switch (permission) {
        'full_control' => text(en: 'Full control', de: 'Volle Kontrolle'),
        'read_write' => text(en: 'Can annotate', de: 'Kann kommentieren'),
        'read_only' => text(en: 'View only', de: 'Nur ansehen'),
        _ => permission,
      };

  String markAll(String status) => switch (status) {
        'cleared' => text(en: 'Mark all as cleared', de: 'Alle als bestätigt markieren'),
        'reconciled' => text(en: 'Mark all as reconciled', de: 'Alle als abgeglichen markieren'),
        _ => text(en: 'Mark all as unreconciled', de: 'Alle als nicht abgeglichen markieren'),
      };
  String marked(int count) => text(
        en: count == 1 ? '1 transaction changed' : '$count transactions changed',
        de: count == 1 ? '1 Transaktion geändert' : '$count Transaktionen geändert',
      );

  @override
  String get gone => text(
        en: 'This account no longer exists',
        de: 'Dieses Konto gibt es nicht mehr',
      );
  @override
  String get unconfirmed => text(
        en: 'No answer from the server. Check the account before you try again.',
        de: 'Keine Antwort vom Server. Prüf das Konto, bevor du es noch einmal versuchst.',
      );

  @override
  String failure(ForkApiException error) {
    // Also refuses more than changing an account, and says what
    final message = error.message;
    final isExplained = error.errorCode == 'forbidden' || error.errorCode == 'deletion_failed';
    return isExplained && message != null ? message : super.failure(error);
  }
}
