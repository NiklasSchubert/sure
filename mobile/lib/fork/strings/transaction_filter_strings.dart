import 'feature_strings.dart';

class TransactionFilterStrings extends FeatureStrings {
  const TransactionFilterStrings(super.locale);
  TransactionFilterStrings.of(super.context) : super.of();

  String get title => 'Filter';
  String get reset => text(en: 'Reset', de: 'Zurücksetzen');
  String removeFilter(String filter) =>
      text(en: 'Remove filter: $filter', de: 'Filter entfernen: $filter');
  String get date => text(en: 'Date', de: 'Datum');
  String get accounts => text(en: 'Accounts', de: 'Konten');
  String get categories => text(en: 'Categories', de: 'Kategorien');
  String get type => text(en: 'Type', de: 'Typ');
  String get amount => text(en: 'Amount', de: 'Betrag');
  String get tags => text(en: 'Tags', de: 'Tags');
  String get income => text(en: 'Income', de: 'Einnahme');
  String get expense => text(en: 'Expense', de: 'Ausgabe');
  String get minAmount => text(en: 'Min', de: 'Min.');
  String get maxAmount => text(en: 'Max', de: 'Max.');
  String get thisMonth => text(en: 'This month', de: 'Dieser Monat');
  String get lastMonth => text(en: 'Last month', de: 'Letzter Monat');
  String get last30Days => text(en: 'Last 30 days', de: 'Letzte 30 Tage');
  String get thisYear => text(en: 'This year', de: 'Dieses Jahr');
  String get customRange => text(en: 'Custom…', de: 'Eigener Zeitraum…');
  String get pendingOnly => text(en: 'Pending only', de: 'Nur ausstehende');
  String get noTagsYet => text(
        en: 'No tagged transactions yet',
        de: 'Noch keine Transaktionen mit Tags',
      );

  String accountCount(int count) => text(
        en: '$count accounts',
        de: count == 1 ? '1 Konto' : '$count Konten',
      );
  String categoryCount(int count) => text(
        en: '$count categories',
        de: count == 1 ? '1 Kategorie' : '$count Kategorien',
      );
  String tagCount(int count) => text(
        en: '$count tags',
        de: count == 1 ? '1 Tag' : '$count Tags',
      );
}
