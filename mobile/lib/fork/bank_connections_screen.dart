import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/sure_spacing.dart';
import 'account_settings.dart';
import 'administration.dart';
import 'administration_page.dart';
import 'administration_service.dart';
import 'device_locale.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'open_link.dart';
import 'setting_choice_sheet.dart';
import 'strings/administration_strings.dart';

enum _Action { sync, cancel, schedule }

class BankConnectionsScreen extends StatefulWidget {
  final AdministrationService? service;
  final OpenLink openLink;

  const BankConnectionsScreen({super.key, this.service, this.openLink = openLinkOutside});

  @override
  State<BankConnectionsScreen> createState() => _BankConnectionsScreenState();
}

class _BankConnectionsScreenState extends State<BankConnectionsScreen>
    with ServerScreen, AdministrationPage<BankConnectionsScreen, List<BankConnection>> {
  static const _pollInterval = Duration(seconds: 3);

  /// Those the server takes, in minutes.
  static const _intervals = [15, 30, 60, 120, 240, 360, 720];

  late final _service = widget.service ?? AdministrationService();
  Timer? _pollTimer;

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  Future<List<BankConnection>> fetch(String token) async {
    _pollTimer?.cancel();
    final connections = await _service.fetchConnections(accessToken: token);
    final isWaiting = connections.any((connection) => connection.isSyncing);
    if (isWaiting && mounted) _pollTimer = Timer(_pollInterval, () => unawaited(reload()));
    return connections;
  }

  Future<void> _perform(_Action action, BankConnection connection) => switch (action) {
        _Action.sync => _change(
            connection,
            (token) => _service.syncConnection(accessToken: token, connection: connection),
          ),
        _Action.cancel => _cancel(connection),
        _Action.schedule => _schedule(connection),
      };

  Future<void> _change(BankConnection connection, Future<void> Function(String token) request) =>
      save(connection.id, (token) async {
        await request(token);
        if (mounted) await reload();
      });

  Future<void> _cancel(BankConnection connection) async {
    final syncId = connection.latestSyncId;
    if (syncId == null) return;
    final message = AdministrationStrings.of(context).cancelling;
    await _change(connection, (token) async {
      await _service.cancelSync(accessToken: token, syncId: syncId);
      showMessage(message);
    });
  }

  Future<void> _schedule(BankConnection connection) async {
    final strings = AdministrationStrings.of(context);
    final choices = [
      SettingChoice(value: '', label: strings.usualSyncOnly),
      for (final minutes in _intervals)
        SettingChoice(value: '$minutes', label: strings.every(minutes)),
    ];
    final current = '${connection.syncIntervalMinutes ?? ''}';
    final chosen = await showSettingChoices(
      context,
      title: strings.frequency,
      choices: choices,
      selected: choices.where((choice) => choice.value == current).firstOrNull,
    );
    if (chosen == null || chosen.value == current || !mounted) return;
    await _change(
      connection,
      (token) => _service.scheduleConnection(
        accessToken: token,
        connection: connection,
        intervalMinutes: int.tryParse(chosen.value),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AdministrationStrings.of(context);
    return buildPage(
      title: strings.connections,
      slivers: (connections) => [
        if (connections.isEmpty)
          SliverToBoxAdapter(
            child: PageMessage(icon: Icons.account_balance_outlined, title: strings.noConnections),
          )
        else
          RowSection(
            rows: [for (final connection in connections) _buildRow(strings, connection)],
          ),
        RowSection(
          title: strings.inBrowser,
          rows: [
            ListTile(
              title: Text(strings.manageConnections),
              trailing: Icon(Icons.open_in_new, semanticLabel: strings.opensBrowser),
              onTap: () => openPage(
                widget.openLink,
                AdministrationService.webPage(AdministrationService.connectionsPage),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRow(AdministrationStrings strings, BankConnection connection) {
    final lastSyncedAt = connection.lastSyncedAt;
    final state = switch (connection) {
      BankConnection(isSyncing: true) => strings.syncing,
      BankConnection(needsAttention: true) => strings.needsAttention,
      BankConnection(lastSyncFailed: true) => strings.lastSyncFailed,
      _ when lastSyncedAt != null =>
        strings.lastSynced(DateFormat.yMMMd(deviceLocale).add_Hm().format(lastSyncedAt)),
      _ => strings.neverSynced,
    };
    final interval = connection.syncIntervalMinutes;
    final hasProblem = connection.needsAttention || connection.lastSyncFailed;
    final actions = {
      if (connection.canSync && !connection.isSyncing) _Action.sync: strings.syncNow,
      if (connection.canCancel) _Action.cancel: strings.cancelSync,
      if (connection.canSchedule) _Action.schedule: strings.frequency,
    };

    return ListTile(
      contentPadding: const EdgeInsets.only(left: SureSpacing.xl, right: SureSpacing.xs),
      leading: RowIcon(switch (connection) {
        BankConnection(isSyncing: true) => Icons.sync,
        _ when hasProblem => Icons.error_outline,
        _ => Icons.account_balance_outlined,
      }),
      title: Text(connection.name),
      subtitle: Text([state, if (interval != null) strings.every(interval)].join('\n')),
      trailing: actions.isEmpty
          ? null
          : PopupMenuButton<_Action>(
              enabled: canSave,
              onSelected: (action) => unawaited(_perform(action, connection)),
              itemBuilder: (_) => [
                for (final MapEntry(key: action, value: label) in actions.entries)
                  PopupMenuItem(value: action, child: Text(label)),
              ],
            ),
    );
  }
}
