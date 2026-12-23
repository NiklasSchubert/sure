import '../api/fork_api_client.dart';
import 'import_export_strings.dart';

class FamilyExportStrings extends ImportExportStrings {
  const FamilyExportStrings(super.locale);
  FamilyExportStrings.of(super.context) : super.of();

  @override
  String get title => text(en: 'Exports', de: 'Exporte');
  String get subtitle => text(
        en: 'All your data as a ZIP file',
        de: 'Alle deine Daten als ZIP-Datei',
      );
  String get newExport => text(en: 'New export', de: 'Neuer Export');
  String get createTitle => text(en: 'Export your data', de: 'Daten exportieren');
  String get createExplanation => text(
        en: 'The file contains all accounts and balances, transactions, trades, categories, tags and '
            'rules of your household. It stays on your server until you delete it.',
        de: 'Die Datei enthält alle Konten und Salden, Transaktionen, Wertpapiergeschäfte, '
            'Kategorien, Tags und Regeln deines Haushalts. Sie bleibt auf deinem Server, bis du sie '
            'löschst.',
      );
  String get create => text(en: 'Export data', de: 'Daten exportieren');
  String get started => text(
        en: 'Export started. You can download it here once it is done.',
        de: 'Export gestartet. Sobald er fertig ist, kannst du ihn hier herunterladen.',
      );
  String get empty => text(en: 'No exports yet', de: 'Noch keine Exporte vorhanden');
  String get adminOnly => text(
        en: 'Only an administrator of your household can export its data',
        de: 'Nur Administratoren deines Haushalts können dessen Daten exportieren',
      );

  String get inProgress => text(en: 'In progress', de: 'Wird ausgeführt');
  String get stuck => text(
        en: 'No progress for an hour',
        de: 'Seit einer Stunde kein Fortschritt',
      );
  String get completed => text(en: 'Complete', de: 'Abgeschlossen');
  String get failed => text(en: 'Failed', de: 'Fehlgeschlagen');

  String get save => text(en: 'Save to phone', de: 'Auf dem Telefon speichern');
  String get share => text(en: 'Share', de: 'Teilen');
  String get markFailed => text(en: 'Mark as failed', de: 'Als fehlgeschlagen markieren');
  String get markFailedQuestion => text(
        en: 'The export stands still, its job was probably interrupted. Mark it as failed? You can '
            'start a new one right away.',
        de: 'Der Export steht still, sein Job wurde wohl unterbrochen. Als fehlgeschlagen markieren? '
            'Du kannst sofort einen neuen starten.',
      );
  String get notCancellable => text(
        en: 'The export may still be running. Try again in an hour.',
        de: 'Der Export läuft vielleicht noch. Versuch es in einer Stunde erneut.',
      );
  String get deleteQuestion => text(en: 'Delete this export?', de: 'Diesen Export löschen?');
  String get deleteExplanation => text(
        en: 'The file is deleted from your server. Your data in Sure stays.',
        de: 'Die Datei wird von deinem Server gelöscht. Deine Daten in Sure bleiben.',
      );
  String get saved => text(en: 'Export saved', de: 'Export gespeichert');
  String get downloadFailed => text(
        en: 'The export could not be downloaded completely',
        de: 'Der Export konnte nicht vollständig heruntergeladen werden',
      );

  @override
  String failure(ForkApiException error, {String? fallback}) => switch (error.errorCode) {
        'forbidden' => adminOnly,
        'not_cancellable' => notCancellable,
        _ => super.failure(error, fallback: fallback),
      };
}
