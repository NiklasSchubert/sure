import '../api/fork_api_client.dart';
import '../transaction_figures.dart';
import 'feature_strings.dart';

class TransactionEditStrings extends FeatureStrings {
  const TransactionEditStrings(super.locale);
  TransactionEditStrings.of(super.context) : super.of();

  String get date => text(en: 'Date', de: 'Datum');
  String get amount => text(en: 'Amount', de: 'Betrag');
  String get type => text(en: 'Type', de: 'Typ');
  String get expense => text(en: 'Expense', de: 'Ausgabe');
  String get income => text(en: 'Income', de: 'Einnahme');
  String get tryAgain => text(en: 'Try again', de: 'Erneut versuchen');
  String get changeCategory => text(en: 'Change category', de: 'Kategorie ändern');
  String get whyLocked => text(en: 'Why is this locked?', de: 'Warum ist das gesperrt?');

  String get more => text(en: 'More', de: 'Mehr');
  String get split => text(en: 'Split', de: 'Aufteilen');
  String get recurring => text(en: 'Recurring', de: 'Wiederkehrend');

  String get fromBank => text(
        en: 'This transaction came from a bank connection or another app, so its date, amount and type stay as reported.',
        de: 'Diese Transaktion stammt aus einer Bankverbindung oder einer anderen App. Datum, Betrag und Typ bleiben deshalb wie gemeldet.',
      );
  String get splitUp => text(
        en: 'This transaction is split. Remove the split to change date, amount or type.',
        de: 'Diese Transaktion ist aufgeteilt. Heb die Aufteilung auf, um Datum, Betrag oder Typ zu ändern.',
      );
  String get partOfTransfer => text(
        en: "This is one side of a transfer, so its amount and type can't change on their own. A new date applies to this side only.",
        de: 'Das ist eine Seite einer Überweisung. Betrag und Typ lassen sich deshalb nicht einzeln ändern. Ein neues Datum gilt nur für diese Seite.',
      );
  String get maybePartOfTransfer => text(
        en: 'This transaction was matched as a transfer. Confirm or reject the match below before you change amount or type.',
        de: 'Diese Transaktion wurde als Überweisung zugeordnet. Bestätige die Zuordnung unten oder lehne sie ab, bevor du Betrag oder Typ änderst.',
      );
  String? lockReason(FigureLock lock) => switch (lock) {
        FigureLock.none => null,
        FigureLock.split => splitUp,
        FigureLock.unknownOrigin => originUnknown,
        FigureLock.fromBank => fromBank,
        FigureLock.transfer => partOfTransfer,
        FigureLock.unconfirmedTransfer => maybePartOfTransfer,
      };
  String entriesDiscarded(FigureLock lock) => [
        text(
          en: 'Nothing was saved, and your entries in the locked fields were undone.',
          de: 'Es wurde nichts gespeichert, und deine Eingaben in den gesperrten Feldern wurden zurückgesetzt.',
        ),
        lockReason(lock),
      ].nonNulls.join(' ');
  String get unsavedEdits => text(
        en: 'You have unsaved changes. Save or undo them first, or wait until they are saved.',
        de: 'Du hast ungespeicherte Änderungen. Speichere sie zuerst, mach sie rückgängig oder warte, bis sie gespeichert sind.',
      );
  String get checkingOrigin => text(
        en: 'Checking whether date, amount and type can be changed…',
        de: 'Es wird geprüft, ob sich Datum, Betrag und Typ ändern lassen …',
      );
  String get originUnknown => text(
        en: 'Could not check whether date, amount and type can be changed.',
        de: 'Es ließ sich nicht prüfen, ob Datum, Betrag und Typ änderbar sind.',
      );

  String get amountMissing => text(en: 'Enter an amount', de: 'Gib einen Betrag ein');
  String get amountInvalid => text(
        en: 'Enter an amount of 0 or more',
        de: 'Gib einen Betrag ab 0 ein',
      );
  String amountTooPrecise(int decimals) {
    if (decimals == 0) {
      return text(
        en: 'This currency has no decimal places',
        de: 'Diese Währung hat keine Nachkommastellen',
      );
    }
    return text(
      en: 'At most $decimals decimal ${decimals == 1 ? 'place' : 'places'}',
      de: 'Höchstens $decimals ${decimals == 1 ? 'Nachkommastelle' : 'Nachkommastellen'}',
    );
  }

  String get saved => text(en: 'Transaction updated', de: 'Transaktion aktualisiert');
  String get checkFields => text(en: 'Check the marked fields', de: 'Prüf die markierten Felder');
  String get offline => text(
        en: 'Transactions can only be changed online',
        de: 'Transaktionen lassen sich nur online ändern',
      );
  String get saveUnconfirmed => text(
        en: 'The server did not confirm the change. Check the transaction before you save again.',
        de: 'Der Server hat die Änderung nicht bestätigt. Prüf die Transaktion, bevor du noch einmal speicherst.',
      );
  String get _saveFailed => text(
        en: 'Could not save the changes',
        de: 'Die Änderungen konnten nicht gespeichert werden',
      );
  String get _notFound => text(
        en: 'This transaction no longer exists',
        de: 'Diese Transaktion gibt es nicht mehr',
      );
  String get _notAllowed => text(
        en: 'This account is shared with you with limited rights, so you cannot make this change',
        de: 'Dieses Konto ist mit eingeschränkten Rechten für dich freigegeben. Diese Änderung ist dir deshalb nicht möglich',
      );

  String failure(ForkApiException error) {
    if (error.isUnsentWrite) return neverSent;
    if (error.isUnauthorized) return signInAgain;
    if (error.statusCode == 404) return _notFound;
    if (error.errorCode == 'forbidden') return _notAllowed;

    final isServerFault = (error.statusCode ?? 500) >= 500;
    return isServerFault ? _saveFailed : error.message ?? _saveFailed;
  }

  String get merchant => text(en: 'Merchant', de: 'Händler');
  String get noMerchant => text(en: 'No merchant', de: 'Kein Händler');
  String get removeMerchant => text(en: 'Remove merchant', de: 'Händler entfernen');
  String get tags => text(en: 'Tags', de: 'Tags');
  String get noTags => text(en: 'No tags', de: 'Keine Tags');
}
