import 'feature_strings.dart';

class SyncStatusStrings extends FeatureStrings {
  const SyncStatusStrings(super.locale);
  SyncStatusStrings.of(super.context) : super.of();

  String get bankSyncing => text(en: 'Syncing bank…', de: 'Bank wird synchronisiert…');

  String bankSyncedAgo(Duration age) => 'Bank ${_ago(age)}';

  String sureSyncedAgo(Duration age) => 'Sure ${_ago(age)}';

  String lastUpdated(Duration age) =>
      text(en: 'Last updated ${_ago(age)}', de: 'Zuletzt aktualisiert ${_ago(age)}');

  String _ago(Duration age) {
    final Duration(inMinutes: minutes, inHours: hours, inDays: days) = age;
    if (minutes < 1) return text(en: 'just now', de: 'gerade eben');
    if (hours < 1) return text(en: '$minutes min ago', de: 'vor $minutes Min.');
    if (days < 1) return text(en: '$hours h ago', de: 'vor $hours Std.');
    return text(en: '$days d ago', de: days == 1 ? 'vor 1 Tag' : 'vor $days Tagen');
  }
}
