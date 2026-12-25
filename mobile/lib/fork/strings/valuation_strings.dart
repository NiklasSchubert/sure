import '../account_valuation.dart';
import '../api/fork_api_client.dart';
import 'account_entry_strings.dart';

/// Loans, property and vehicles have words of their own on the web.
class ValuationStrings extends AccountEntryStrings {
  final String _accountType;

  const ValuationStrings(super.locale, this._accountType);
  ValuationStrings.of(super.context, this._accountType) : super.of();

  // Masculine in German for every type, which the sentences below rely on
  String get _balance => switch (_accountType) {
        'loan' => text(en: 'loan balance', de: 'Kreditsaldo'),
        'property' => text(en: 'property value', de: 'Immobilienwert'),
        'vehicle' => text(en: 'vehicle value', de: 'Fahrzeugwert'),
        _ => text(en: 'balance', de: 'Kontostand'),
      };

  String get title => switch (_accountType) {
        'loan' => text(en: 'Principal updates', de: 'Änderungen des Darlehensbetrags'),
        'property' || 'vehicle' => text(en: 'Value updates', de: 'Wertänderungen'),
        _ => text(en: 'Balance updates', de: 'Kontostandsänderungen'),
      };
  String get _update => switch (_accountType) {
        'loan' => text(en: 'Principal update', de: 'Änderung des Darlehensbetrags'),
        'property' || 'vehicle' => text(en: 'Value update', de: 'Wertänderung'),
        _ => text(en: 'Balance update', de: 'Kontostandsänderung'),
      };
  String get _openingBalance => switch (_accountType) {
        'loan' => text(en: 'Original principal', de: 'Ursprünglicher Darlehensbetrag'),
        'property' || 'vehicle' => text(en: 'Original purchase price', de: 'Ursprünglicher Kaufpreis'),
        _ => text(en: 'Opening balance', de: 'Eröffnungssaldo'),
      };
  String get currentBalance => switch (_accountType) {
        'loan' => text(en: 'Current loan balance', de: 'Aktuelle Restschuld'),
        'property' || 'vehicle' => text(en: 'Current market value', de: 'Aktueller Marktwert'),
        _ => text(en: 'Current balance', de: 'Aktueller Kontostand'),
      };

  String kind(ValuationKind kind) => switch (kind) {
        ValuationKind.openingBalance => _openingBalance,
        ValuationKind.currentBalance => currentBalance,
        ValuationKind.update => _update,
      };

  String get updateBalance => text(en: 'Update $_balance', de: '$_balance aktualisieren');
  String get editUpdate => text(en: 'Edit ${_update.toLowerCase()}', de: 'Änderung bearbeiten');
  String get newBalance => text(en: 'New $_balance', de: 'Neuer $_balance');
  String get balanceOnDate => text(en: 'Account value on date', de: 'Kontowert am Stichtag');
  String get empty => text(
        en: 'No ${title.toLowerCase()} in this account yet',
        de: 'Noch keine $title in diesem Konto',
      );

  String get confirmTitle => text(en: 'Update the $_balance?', de: '$_balance aktualisieren?');
  String balanceWillBe(String date) => text(
        en: 'New $_balance on $date',
        de: 'Neuer $_balance am $date',
      );
  String balanceSoFar(String date) => text(
        en: 'Previous $_balance on $date',
        de: 'Bisheriger $_balance am $date',
      );
  String get holdingsValue => text(en: 'Holdings value', de: 'Wert der Bestände');
  String get brokerageCash => text(en: 'Brokerage cash', de: 'Barmittel im Depot');
  String replaces(ValuationKind replaced, String amount) => text(
        en: 'This overwrites an entry on the same day: ${kind(replaced)}, $amount',
        de: 'Das überschreibt einen Eintrag vom selben Tag: ${kind(replaced)}, $amount',
      );
  String get recalculationNotice => text(
        en: 'All later transactions and balances are recalculated from it.',
        de: 'Alle späteren Transaktionen und Salden werden auf dieser Basis neu berechnet.',
      );

  String get saved => text(
        en: '${_balance[0].toUpperCase()}${_balance.substring(1)} updated',
        de: '$_balance aktualisiert',
      );
  String get deleted => text(en: 'Entry deleted', de: 'Eintrag gelöscht');
  String get deleteQuestion => text(en: 'Delete this entry?', de: 'Diesen Eintrag löschen?');
  String get dateTaken => text(
        en: 'There is already an entry on this day. Edit or delete that one first.',
        de: 'Für diesen Tag gibt es schon einen Eintrag. Bearbeite oder lösch zuerst diesen.',
      );

  @override
  String get recalculating => text(
        en: 'The $_balance is being recalculated',
        de: 'Der $_balance wird neu berechnet',
      );
  @override
  String get recalculationOverdue => text(
        en: 'The $_balance has not been updated yet, so it may be out of date',
        de: 'Der $_balance wurde noch nicht aktualisiert und ist vielleicht veraltet',
      );

  @override
  String failure(ForkApiException error) =>
      error.errorCode == 'date_taken' ? dateTaken : super.failure(error);
}
