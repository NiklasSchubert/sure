import 'feature_strings.dart';

class BulkEditStrings extends FeatureStrings {
  const BulkEditStrings(super.locale);
  BulkEditStrings.of(super.context) : super.of();

  String get setCategory => text(en: 'Set category', de: 'Kategorie festlegen');
  String get setTags => text(en: 'Set tags', de: 'Tags festlegen');
  String get noTags => text(en: 'No tags yet', de: 'Noch keine Tags');
  String get overwriteTagsTitle => text(en: 'Overwrite tags?', de: 'Tags überschreiben?');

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
