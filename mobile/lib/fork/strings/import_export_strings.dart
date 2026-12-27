import '../api/fork_api_client.dart';
import '../phone_files.dart';
import 'feature_strings.dart';

/// The entry in More, and what exports, statements and imports share.
class ImportExportStrings extends FeatureStrings {
  const ImportExportStrings(super.locale);
  ImportExportStrings.of(super.context) : super.of();

  String get title => text(en: 'Import and export', de: 'Import und Export');
  String get moreSubtitle => text(
        en: 'Export your data, file statements, import CSV files',
        de: 'Daten exportieren, Kontoauszüge ablegen, CSV-Dateien importieren',
      );
  String get needsConnection => text(
        en: 'All of this needs a connection to your server.',
        de: 'Für all das brauchst du eine Verbindung zu deinem Server.',
      );

  String get offline => text(
        en: 'No connection to the server. Nothing here works offline.',
        de: 'Keine Verbindung zum Server. Offline funktioniert hier nichts.',
      );
  String get unsupported => text(
        en: 'Your server cannot do this from the app yet',
        de: 'Dein Server kann das über die App noch nicht',
      );
  String get missing => text(
        en: 'This no longer exists. The list was updated.',
        de: 'Das gibt es nicht mehr. Die Liste wurde aktualisiert.',
      );
  String get accountUnavailable => text(
        en: 'You cannot change this account, or it no longer exists. Choose another one.',
        de: 'Du kannst dieses Konto nicht ändern, oder es existiert nicht mehr. Wähl ein anderes.',
      );
  String get noAnswer => text(
        en: 'No answer from the server. Check in the list whether it worked before you try again.',
        de: 'Keine Antwort vom Server. Sieh in der Liste nach, ob es geklappt hat, bevor du es '
            'noch einmal versuchst.',
      );
  String get actionFailed => text(en: 'That did not work', de: 'Das hat nicht geklappt');
  String get loadFailed => text(en: 'Could not load this', de: 'Das konnte nicht geladen werden');

  String get filesUnavailable => text(
        en: 'The app cannot choose or save files on this phone. Use Sure in the browser.',
        de: 'Auf diesem Telefon kann die App keine Dateien auswählen oder speichern. Nutz Sure im '
            'Browser.',
      );
  String get fileFailed => text(
        en: 'The file could not be read or saved',
        de: 'Die Datei konnte nicht gelesen oder gespeichert werden',
      );
  String fileTooLarge(int megabytes) => text(
        en: 'The file is too large. The limit is $megabytes MB.',
        de: 'Die Datei ist zu groß. Erlaubt sind höchstens $megabytes MB.',
      );

  String uploading(int percent) =>
      text(en: 'Uploading, $percent %', de: 'Wird hochgeladen, $percent %');
  String get processing => text(
        en: 'Uploaded, the server is reading the file',
        de: 'Hochgeladen, der Server liest die Datei',
      );
  String downloading(int percent) =>
      text(en: 'Downloading, $percent %', de: 'Wird heruntergeladen, $percent %');
  String get open => text(en: 'Open', de: 'Öffnen');
  String get noViewer => text(
        en: 'No app on this phone opens this kind of file. Save or share it instead.',
        de: 'Auf diesem Telefon öffnet keine App diese Art von Datei. Speicher oder teil sie '
            'stattdessen.',
      );
  String get save => text(en: 'Save to phone', de: 'Auf dem Telefon speichern');
  String get share => text(en: 'Share', de: 'Teilen');
  String get saved => text(en: 'File saved', de: 'Datei gespeichert');
  String get downloadFailed => text(
        en: 'The file could not be downloaded completely',
        de: 'Die Datei konnte nicht vollständig heruntergeladen werden',
      );
  String get chooseAccount => text(en: 'Choose an account', de: 'Konto wählen');
  String get noAccounts => text(
        en: 'There are no accounts to choose from',
        de: 'Es gibt keine Konten zur Auswahl',
      );
  String get openWeb => text(en: 'Open in the browser', de: 'Im Browser öffnen');
  String get openWebFailed => text(
        en: 'The browser could not be opened',
        de: 'Der Browser konnte nicht geöffnet werden',
      );

  /// [fallback] for what only the server could word, which it does not for reads.
  String failure(ForkApiException error, {String? fallback}) {
    if (error.isUnsentWrite) return neverSent;
    if (error.isUnauthorized) return signInAgain;
    if (error.isNetworkError) return offline;
    if (error.statusCode == 404) {
      return switch (error.errorCode) {
        'record_not_found' => missing,
        // Of an account given along
        'not_found' => accountUnavailable,
        _ => unsupported,
      };
    }
    final isServerFault = (error.statusCode ?? 0) >= 500;
    return fallback ?? (isServerFault ? actionFailed : error.message ?? actionFailed);
  }

  String fileFailure(PhoneFilesFailure reason, {int? maxMegabytes}) => switch (reason) {
        PhoneFilesFailure.unavailable => filesUnavailable,
        PhoneFilesFailure.tooLarge when maxMegabytes != null => fileTooLarge(maxMegabytes),
        _ => fileFailed,
      };
}
