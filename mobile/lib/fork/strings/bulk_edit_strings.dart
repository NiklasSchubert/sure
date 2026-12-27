import '../api/fork_api_client.dart';
import 'transaction_edit_strings.dart';

class BulkEditStrings extends TransactionEditStrings {
  const BulkEditStrings(super.locale);
  BulkEditStrings.of(super.context) : super.of();

  String get setCategory => text(en: 'Set category', de: 'Kategorie festlegen');
  String get setTags => text(en: 'Set tags', de: 'Tags festlegen');
  @override
  String get noTags => text(en: 'No tags yet', de: 'Noch keine Tags');
  String get overwriteTagsTitle => text(en: 'Overwrite tags?', de: 'Tags überschreiben?');

  String get editFields => text(
        en: 'Edit date, merchant and notes',
        de: 'Datum, Händler und Notizen bearbeiten',
      );
  String editCount(int count) => text(
        en: count == 1 ? 'Edit 1 transaction' : 'Edit $count transactions',
        de: count == 1 ? '1 Transaktion bearbeiten' : '$count Transaktionen bearbeiten',
      );
  String get emptyFieldsHint => text(
        en: 'What you leave empty stays as it is. Date and merchant of transfers do not change. Split transactions are skipped, and their parts keep their date.',
        de: 'Was du leer lässt, bleibt unverändert. Bei Überweisungen bleiben Datum und Händler, wie sie sind. Aufgeteilte Transaktionen werden übersprungen, ihre Teile behalten ihr Datum.',
      );
  String get noChange => text(en: 'No change', de: 'Keine Änderung');
  String get notes => text(en: 'Notes', de: 'Notizen');
  String get nothingEntered => text(
        en: 'Fill in at least one field',
        de: 'Füll mindestens ein Feld aus',
      );
  String get _unsupported => text(
        en: "Your server can't do this yet. Update it first.",
        de: 'Dein Server kann das noch nicht. Aktualisiere ihn zuerst.',
      );

  String bulkFailure(ForkApiException error) {
    if (error.statusCode == 404) return _unsupported;
    return error.mayHaveSucceeded ? saveUnconfirmed : failure(error);
  }

  String selectedCount(int count) => text(en: '$count selected', de: '$count ausgewählt');

  String tagOverwriteWarning(List<String> transactionNames) {
    const listedCount = 2;
    final isSingle = transactionNames.length == 1;
    final listed = transactionNames.take(listedCount).join(', ');
    final unlistedCount = transactionNames.length - listedCount;
    final more = unlistedCount > 0
        ? text(en: ' and $unlistedCount more', de: ' und $unlistedCount weiteren')
        : '';
    final transactions = text(
      en: isSingle ? 'the transaction' : 'the transactions',
      de: isSingle ? 'der Transaktion' : 'den Transaktionen',
    );
    return text(
      en: 'Applying this action would overwrite tags in $transactions $listed$more',
      de: 'Diese Aktion würde Tags in $transactions $listed$more überschreiben',
    );
  }

  String updateResult({
    required int updated,
    required int failed,
    required int skipped,
  }) {
    return [
      text(
        en: updated == 1 ? 'Updated 1 transaction' : 'Updated $updated transactions',
        de: updated == 1 ? '1 Transaktion aktualisiert' : '$updated Transaktionen aktualisiert',
      ),
      if (failed > 0) text(en: '$failed failed', de: '$failed fehlgeschlagen'),
      if (skipped > 0) text(en: '$skipped skipped', de: '$skipped übersprungen'),
    ].join(', ');
  }
}
