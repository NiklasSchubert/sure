import 'transaction_edit_strings.dart';

class TransactionDetailsStrings extends TransactionEditStrings {
  const TransactionDetailsStrings(super.locale);
  TransactionDetailsStrings.of(super.context) : super.of();

  String get protected => text(en: 'Protected from sync', de: 'Vor Sync geschützt');
  String get protectedDescription => text(
        en: "Your edits to this transaction won't be overwritten by a bank sync.",
        de: 'Deine Änderungen an dieser Transaktion werden vom Bank-Sync nicht überschrieben.',
      );
  String lockedFields(List<String> fields) {
    final names = fields.map(_fieldName).toSet().join(', ');
    return text(en: 'Locked fields: $names', de: 'Gesperrte Felder: $names');
  }

  String _fieldName(String field) => switch (field) {
        'name' => text(en: 'Name', de: 'Name'),
        'date' => date,
        'amount' => text(en: 'Amount', de: 'Betrag'),
        'currency' => text(en: 'Currency', de: 'Währung'),
        'notes' => text(en: 'Notes', de: 'Notizen'),
        'excluded' => text(en: 'Excluded', de: 'Ausgeschlossen'),
        'category_id' => text(en: 'Category', de: 'Kategorie'),
        'merchant_id' => merchant,
        'tag_ids' => tags,
        'kind' => text(en: 'Type', de: 'Typ'),
        'investment_activity_label' => activity,
        _ => field,
      };

  String get unlock => text(en: 'Allow sync to update', de: 'Sync-Updates zulassen');
  String get unlockQuestion => text(
        en: 'Allow sync to update this transaction?',
        de: 'Soll der Sync diese Transaktion aktualisieren dürfen?',
      );
  String get unlockWarning => text(
        en: 'Your changes may be overwritten on the next sync.',
        de: 'Deine Änderungen können beim nächsten Sync überschrieben werden.',
      );
  String get unlocked => text(
        en: 'The next sync may update this transaction',
        de: 'Der nächste Sync darf diese Transaktion aktualisieren',
      );

  String get activity => text(en: 'Activity type', de: 'Aktivitätsart');
  String get noActivity => text(en: 'None', de: 'Keine');
  String get activitySaved => text(en: 'Activity type saved', de: 'Aktivitätsart gespeichert');
  String activityName(String label) => switch (label) {
        'Buy' => text(en: label, de: 'Kaufen'),
        'Sell' => text(en: label, de: 'Verkaufen'),
        'Dividend' => text(en: label, de: 'Dividende'),
        'Reinvestment' => text(en: label, de: 'Reinvestition'),
        'Interest' => text(en: label, de: 'Zinsen'),
        'Fee' => text(en: label, de: 'Gebühr'),
        'Transfer' => transfer,
        'Contribution' => text(en: label, de: 'Einlage'),
        'Withdrawal' => text(en: label, de: 'Entnahme'),
        'Exchange' => text(en: label, de: 'Umtausch'),
        'Other' => text(en: label, de: 'Sonstige'),
        _ => label,
      };
}
