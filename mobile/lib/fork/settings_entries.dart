import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import 'bank_connections_screen.dart';
import 'bank_sync_scope.dart';
import 'display_settings_screen.dart';
import 'household_settings_screen.dart';
import 'profile_settings_screen.dart';
import 'security_settings_screen.dart';
import 'server_pages_screen.dart';
import 'strings/account_settings_strings.dart';
import 'strings/administration_strings.dart';
import 'strings/security_strings.dart';

class _SettingsEntry {
  final IconData icon;
  final String title;
  final String subtitle;
  final WidgetBuilder screen;

  /// Whether the web links it for guests with the intro layout too.
  final bool isInIntroLayout;

  const _SettingsEntry({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.screen,
    this.isInIntroLayout = false,
  });
}

/// In the order the settings list them, above upstream's own rows.
List<_SettingsEntry> _entries(BuildContext context) => [
      _SettingsEntry(
        icon: Icons.person_outline,
        title: AccountSettingsStrings.of(context).profile,
        subtitle: AccountSettingsStrings.of(context).profileSubtitle,
        screen: (_) => const ProfileSettingsScreen(),
        isInIntroLayout: true,
      ),
      _SettingsEntry(
        icon: Icons.house_outlined,
        title: AccountSettingsStrings.of(context).household,
        subtitle: AccountSettingsStrings.of(context).householdSubtitle,
        screen: (_) => const HouseholdSettingsScreen(),
      ),
      _SettingsEntry(
        icon: Icons.shield_outlined,
        title: SecurityStrings.of(context).title,
        subtitle: SecurityStrings.of(context).subtitle,
        screen: (_) => const SecuritySettingsScreen(),
      ),
      _SettingsEntry(
        icon: Icons.tune,
        title: AccountSettingsStrings.of(context).display,
        subtitle: AccountSettingsStrings.of(context).displaySubtitle,
        screen: (_) => const DisplaySettingsScreen(),
      ),
      _SettingsEntry(
        icon: Icons.account_balance_outlined,
        title: AdministrationStrings.of(context).connections,
        subtitle: AdministrationStrings.of(context).connectionsSubtitle,
        screen: (_) => const BankConnectionsScreen(),
      ),
      _SettingsEntry(
        icon: Icons.dns_outlined,
        title: AdministrationStrings.of(context).server,
        subtitle: AdministrationStrings.of(context).serverSubtitle,
        screen: (_) => const ServerPagesScreen(),
      ),
    ];

List<Widget> forkSettingsRows(BuildContext context) {
  final isIntroLayout = context.watch<AuthProvider>().user?.isIntroLayout ?? false;
  return [
    for (final entry in _entries(context))
      if (entry.isInIntroLayout || !isIntroLayout)
        ListTile(
          leading: Icon(entry.icon),
          title: Text(entry.title),
          subtitle: Text(entry.subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, BankSyncScope.route<void>(context, entry.screen)),
        ),
  ];
}
