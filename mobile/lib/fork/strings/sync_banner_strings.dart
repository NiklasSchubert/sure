import 'feature_strings.dart';

class SyncBannerStrings extends FeatureStrings {
  const SyncBannerStrings(super.locale);
  SyncBannerStrings.of(super.context) : super.of();

  String get offline => text(en: 'You are offline', de: 'Du bist offline');
  String get syncing => text(en: 'Syncing…', de: 'Wird synchronisiert…');
  String get synced => text(en: 'Synced', de: 'Synchronisiert');
  String get failed => text(en: 'Sync failed', de: 'Synchronisierung fehlgeschlagen');
  String get syncNow => text(en: 'Sync', de: 'Synchronisieren');

  String unsent(int count) => text(
        en: count == 1 ? '1 change not sent yet' : '$count changes not sent yet',
        de: count == 1
            ? '1 Änderung noch nicht gesendet'
            : '$count Änderungen noch nicht gesendet',
      );

  String refused(int count) => text(
        en: count == 1
            ? 'Sure refused 1 transaction. Tap it in the list to fix it.'
            : 'Sure refused $count transactions. Tap them in the list to fix it.',
        de: count == 1
            ? 'Sure hat 1 Transaktion abgelehnt. Tippe sie in der Liste an, um das zu klären.'
            : 'Sure hat $count Transaktionen abgelehnt. Tippe sie in der Liste an, um das zu klären.',
      );
}
