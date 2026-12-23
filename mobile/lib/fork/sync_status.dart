import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/log_service.dart';
import '../services/sync_service.dart';
import 'balance_state_hint.dart';
import 'bank_sync_controller.dart';
import 'strings/sync_status_strings.dart';

/// When the app last downloaded transactions from Sure, kept across restarts
/// because [SyncService] only knows the current session's.
class SurePullClock extends ChangeNotifier {
  static const _prefsKey = 'fork.last_sure_pull';

  final SyncService _syncService;
  DateTime? _lastPulledAt;

  SurePullClock(this._syncService) {
    _syncService.addListener(_onSyncChanged);
    _load();
  }

  DateTime? get lastPulledAt => _lastPulledAt;

  @override
  void dispose() {
    _syncService.removeListener(_onSyncChanged);
    super.dispose();
  }

  void _onSyncChanged() {
    final pulledAt = _syncService.lastSyncTime;
    if (pulledAt == null || pulledAt == _lastPulledAt) return;
    _lastPulledAt = pulledAt;
    notifyListeners();
    _save(pulledAt);
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = DateTime.tryParse(prefs.getString(_prefsKey) ?? '');
      if (stored == null || _lastPulledAt != null) return;
      _lastPulledAt = stored;
      notifyListeners();
    } catch (e) {
      LogService.instance.warning('SurePullClock', 'Could not load the last pull time: ${e.runtimeType}');
    }
  }

  Future<void> _save(DateTime pulledAt) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, pulledAt.toIso8601String());
    } catch (e) {
      LogService.instance.warning('SurePullClock', 'Could not save the last pull time: ${e.runtimeType}');
    }
  }
}

/// "Sure 5 min ago · Bank 2 h ago", or null before either has happened.
String? syncStatusText({
  required SyncStatusStrings strings,
  required DateTime? surePulledAt,
  required DateTime? bankSyncedAt,
  required bool bankSyncing,
  required DateTime now,
}) {
  final parts = [
    if (surePulledAt != null) strings.sureSyncedAgo(now.difference(surePulledAt)),
    if (bankSyncing)
      strings.bankSyncing
    else if (bankSyncedAt != null)
      strings.bankSyncedAgo(now.difference(bankSyncedAt)),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

// Nullable lookups: screens are also built outside BankSyncScope, in the
// signed-out intro layout and in upstream's widget tests.
String? watchSyncStatusText(BuildContext context) {
  final bankSync = context.watch<BankSyncController?>();
  return syncStatusText(
    strings: SyncStatusStrings.of(context),
    surePulledAt: context.watch<SurePullClock?>()?.lastPulledAt,
    bankSyncedAt: bankSync?.lastSyncedAt,
    bankSyncing: bankSync?.isSyncing ?? false,
    now: DateTime.now(),
  );
}

/// An app bar title with the sync status in small text beneath it.
class SyncStatusTitle extends StatelessWidget {
  final String title;

  const SyncStatusTitle({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    return TitleWithStatus(title: title, status: watchSyncStatusText(context));
  }
}

class TitleWithStatus extends StatelessWidget {
  final String title;
  final String? status;

  const TitleWithStatus({super.key, required this.title, required this.status});

  @override
  Widget build(BuildContext context) {
    final titleText = Text(title);
    final statusText = status;
    if (statusText == null) return titleText;

    final theme = Theme.of(context);
    final statusStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [titleText, Text(statusText, style: statusStyle)],
    );
  }
}

/// The sync status as a line of its own, for screens without an app bar.
class SyncStatusLine extends StatelessWidget {
  const SyncStatusLine({super.key});

  @override
  Widget build(BuildContext context) {
    final status = watchSyncStatusText(context);
    if (status == null) return const BalanceStateHint();

    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            status,
            style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        const BalanceStateHint(),
      ],
    );
  }
}
