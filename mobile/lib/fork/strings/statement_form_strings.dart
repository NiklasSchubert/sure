import '../api/fork_api_client.dart';
import 'account_entry_strings.dart';

class StatementFormStrings extends AccountEntryStrings {
  const StatementFormStrings(super.locale);
  StatementFormStrings.of(super.context) : super.of();

  String get title => text(en: 'Edit statement', de: 'Kontoauszug bearbeiten');
  String get explanation => text(
        en: 'Sure read these details from the file. They help to find the account and to check its '
            'balances.',
        de: 'Diese Angaben hat Sure aus der Datei gelesen. Sie helfen, das Konto zu finden und '
            'dessen Salden zu prüfen.',
      );
  String get periodStart => text(en: 'Period from', de: 'Zeitraum von');
  String get periodEnd => text(en: 'Period to', de: 'Zeitraum bis');
  String get periodReversed => text(
        en: 'The period ends before it starts',
        de: 'Der Zeitraum endet, bevor er beginnt',
      );
  String get openingBalance => text(en: 'Opening balance', de: 'Anfangssaldo');
  String get closingBalance => text(en: 'Closing balance', de: 'Schlusssaldo');
  String get currency => text(en: 'Currency', de: 'Währung');
  String get institution => text(en: 'Bank', de: 'Bank');
  String get accountName => text(en: 'Account name', de: 'Kontoname');
  String get accountLast4 => text(
        en: 'Last four digits of the account',
        de: 'Letzte vier Ziffern des Kontos',
      );
  String get saved => text(en: 'Statement saved', de: 'Kontoauszug gespeichert');

  @override
  String get gone => text(
        en: 'This statement no longer exists',
        de: 'Diesen Kontoauszug gibt es nicht mehr',
      );

  @override
  String failure(ForkApiException error) =>
      error.errorCode == 'record_not_found' ? gone : super.failure(error);
}
