import '../account_trade.dart';
import 'account_entry_strings.dart';

class TradeStrings extends AccountEntryStrings {
  const TradeStrings(super.locale);
  TradeStrings.of(super.context) : super.of();

  String get title => 'Trades';
  String get newTrade => text(en: 'New trade', de: 'Neuer Trade');
  String get editTrade => text(en: 'Edit trade', de: 'Trade bearbeiten');
  String get empty => text(en: 'No trades in this account yet', de: 'Noch keine Trades in diesem Konto');
  String get tradeType => text(en: 'Type', de: 'Typ');
  String get security => text(en: 'Security', de: 'Wertpapier');
  String get securityOptional => text(en: 'Security (optional)', de: 'Wertpapier (optional)');
  String get noSecurity => text(en: 'None', de: 'Keins');
  String get chooseSecurity => text(en: 'Choose a security', de: 'Wertpapier auswählen');
  String get noSecuritiesHeld => text(
        en: 'A dividend needs a security this account has held. Enter its purchase first.',
        de: 'Für eine Dividende braucht es ein Wertpapier aus diesem Konto. Erfasse zuerst den Kauf.',
      );
  String get quantity => text(en: 'Quantity', de: 'Menge');
  String get price => text(en: 'Price per share', de: 'Preis pro Anteil');
  String get fee => text(en: 'Transaction fee', de: 'Transaktionsgebühr');
  String get currency => text(en: 'Currency', de: 'Währung');
  String get exclude => text(en: 'Exclude from analytics', de: 'Von Analysen ausschließen');
  String get excludeHint => text(
        en: 'This trade will not be included in reports and calculations',
        de: 'Dieser Trade wird nicht in Berichten und Berechnungen berücksichtigt',
      );
  String get linkedHint => text(
        en: 'This trade was imported, so its figures cannot be changed here.',
        de: 'Dieser Trade wurde importiert, seine Zahlen lassen sich hier nicht ändern.',
      );
  String shares(String quantity, String price) => '$quantity × $price';

  String type(TradeType type) => activity(switch (type) {
        TradeType.buy => 'Buy',
        TradeType.sell => 'Sell',
        TradeType.dividend => 'Dividend',
        TradeType.interest => 'Interest',
      });

  /// The server's activity labels.
  String activity(String label) => switch (label) {
        'Buy' => text(en: 'Buy', de: 'Kaufen'),
        'Sell' => text(en: 'Sell', de: 'Verkaufen'),
        'Dividend' => text(en: 'Dividend', de: 'Dividende'),
        'Interest' => text(en: 'Interest', de: 'Zinsen'),
        'Contribution' => text(en: 'Contribution', de: 'Einlage'),
        'Withdrawal' => text(en: 'Withdrawal', de: 'Entnahme'),
        'Exchange' => text(en: 'Exchange', de: 'Umtausch'),
        'Fee' => text(en: 'Fee', de: 'Gebühr'),
        'Reinvestment' => text(en: 'Reinvestment', de: 'Reinvestition'),
        'Transfer' => transfer,
        'Other' => text(en: 'Other', de: 'Sonstige'),
        _ => label,
      };

  String get searchSecurity => text(en: 'Ticker, name or ISIN', de: 'Ticker, Name oder ISIN');
  String get search => text(en: 'Search', de: 'Suchen');
  String get nothingFound => text(en: 'No securities found', de: 'Keine Wertpapiere gefunden');
  String get noProvider => text(
        en: 'Your server has no price provider, so enter the ticker yourself.',
        de: 'Dein Server hat keinen Kursanbieter, gib den Ticker daher selbst ein.',
      );
  String useTicker(String ticker) => text(
        en: 'Use “$ticker” as the ticker',
        de: '„$ticker“ als Ticker verwenden',
      );

  String get saved => text(en: 'Trade saved', de: 'Trade gespeichert');
  String get deleted => text(en: 'Trade deleted', de: 'Trade gelöscht');
  String get deleteQuestion => text(en: 'Delete this trade?', de: 'Diesen Trade löschen?');
}
