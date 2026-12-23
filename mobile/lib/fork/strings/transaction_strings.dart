import 'feature_strings.dart';

class TransactionStrings extends FeatureStrings {
  const TransactionStrings(super.locale);
  TransactionStrings.of(super.context) : super.of();

  String get transactionsTab => text(en: 'Transactions', de: 'Transaktionen');
  String get searchTransactions => text(en: 'Search transactions', de: 'Transaktionen suchen');
  String get filters => text(en: 'Filters', de: 'Filter');
  String get pending => text(en: 'Pending', de: 'Ausstehend');
  String get transferHint => text(en: 'Transfer?', de: 'Überweisung?');
  String get possibleDuplicate => text(en: 'Duplicate?', de: 'Duplikat?');
  String get autoMatched => text(en: 'Auto-matched', de: 'Automatisch zugeordnet');
  String get noTransactionsThisMonth => text(
        en: 'No transactions this month',
        de: 'Keine Transaktionen in diesem Monat',
      );
  String get noMatchingTransactions => text(
        en: 'No matching transactions',
        de: 'Keine passenden Transaktionen',
      );

  String transactionCount(int count) => text(
        en: count == 1 ? '1 transaction' : '$count transactions',
        de: count == 1 ? '1 Transaktion' : '$count Transaktionen',
      );
}
