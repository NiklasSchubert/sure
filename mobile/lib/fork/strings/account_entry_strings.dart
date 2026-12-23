import '../api/fork_api_client.dart';
import 'feature_strings.dart';

/// What the texts of balance updates and trades share.
abstract class AccountEntryStrings extends FeatureStrings {
  const AccountEntryStrings(super.locale);
  AccountEntryStrings.of(super.context) : super.of();

  String get date => text(en: 'Date', de: 'Datum');
  String get notes => text(en: 'Notes', de: 'Notizen');
  String get amount => text(en: 'Amount', de: 'Betrag');
  String get loadMore => text(en: 'Show more', de: 'Mehr anzeigen');
  String get tryAgain => text(en: 'Try again', de: 'Erneut versuchen');
  String get checkAgain => text(en: 'Recalculate', de: 'Neu berechnen');
  String get cannotUndo => text(
        en: 'This action cannot be undone.',
        de: 'Diese Aktion kann nicht rückgängig gemacht werden.',
      );
  String get readOnly => text(
        en: 'You can view this account, but not change it.',
        de: 'Du kannst dieses Konto ansehen, aber nicht ändern.',
      );

  String get recalculating => text(
        en: 'The balance is being recalculated',
        de: 'Der Kontostand wird neu berechnet',
      );
  String get recalculationOverdue => text(
        en: 'The balance has not been updated yet, so it may be out of date',
        de: 'Der Kontostand wurde noch nicht aktualisiert und ist vielleicht veraltet',
      );

  String get numberInvalid => text(en: 'Enter a number', de: 'Gib eine Zahl ein');
  String get numberTooLarge => text(en: 'The number is too large', de: 'Die Zahl ist zu groß');
  String get mustBePositive => text(
        en: 'Enter a number greater than 0',
        de: 'Gib eine Zahl größer als 0 ein',
      );
  String get mustNotBeNegative => text(
        en: 'Enter a number of at least 0',
        de: 'Gib eine Zahl ab 0 ein',
      );
  String tooManyDecimals(int allowed) => allowed == 0
      ? text(en: 'No decimals possible', de: 'Keine Nachkommastellen möglich')
      : text(
          en: 'At most $allowed decimals',
          de: allowed == 1 ? 'Höchstens 1 Nachkommastelle' : 'Höchstens $allowed Nachkommastellen',
        );

  String get offline => text(
        en: 'No connection to the server',
        de: 'Keine Verbindung zum Server',
      );
  String get unsupported => text(
        en: "Your server can't do this yet. Update it first.",
        de: 'Dein Server kann das noch nicht. Aktualisiere ihn zuerst.',
      );
  String get unconfirmed => text(
        en: 'No answer from the server. Check the list before you try again.',
        de: 'Keine Antwort vom Server. Prüf die Liste, bevor du es noch einmal versuchst.',
      );
  String get serverFailed => text(
        en: 'The server could not do this',
        de: 'Der Server konnte das nicht ausführen',
      );
  String get gone => text(en: 'This entry no longer exists', de: 'Diesen Eintrag gibt es nicht mehr');

  String failure(ForkApiException error) {
    final status = error.statusCode;
    if (error.isUnsentWrite) return neverSent;
    if (status == null) return offline;
    if (error.isUnauthorized) return signInAgain;
    if (status == 404) return isGone(error) ? gone : unsupported;
    if (error.errorCode == 'forbidden') return readOnly;
    if (status >= 500) return serverFailed;
    return error.message ?? serverFailed;
  }

  /// A server without the endpoint also answers 404, but without this code.
  static bool isGone(ForkApiException error) =>
      error.statusCode == 404 && error.errorCode == 'not_found';
}
