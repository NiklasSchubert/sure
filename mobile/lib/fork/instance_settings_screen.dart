import 'dart:async';

import 'package:flutter/material.dart';

import 'administration.dart';
import 'administration_page.dart';
import 'administration_service.dart';
import 'import_export_widgets.dart';
import 'instance_setting_group_screen.dart';
import 'list_page_parts.dart';
import 'strings/administration_strings.dart';

/// The settings of a self-hosted server. It names the groups and their fields, so that
/// new ones need no update of the app.
class InstanceSettingsScreen extends StatefulWidget {
  final AdministrationService service;

  const InstanceSettingsScreen({super.key, required this.service});

  @override
  State<InstanceSettingsScreen> createState() => _InstanceSettingsScreenState();
}

class _InstanceSettingsScreenState extends State<InstanceSettingsScreen>
    with ServerScreen, AdministrationPage<InstanceSettingsScreen, List<InstanceSettingGroupTitle>> {
  @override
  Future<List<InstanceSettingGroupTitle>> fetch(String token) =>
      widget.service.fetchInstanceSettingGroups(accessToken: token);

  @override
  Widget build(BuildContext context) {
    return buildPage(
      title: AdministrationStrings.of(context).selfHosting,
      slivers: (groups) => [
        RowSection(
          rows: [
            for (final group in groups)
              ListTile(
                title: Text(group.title),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(open<void>(
                  (_) => InstanceSettingGroupScreen(
                    service: widget.service,
                    groupKey: group.key,
                    title: group.title,
                  ),
                )),
              ),
          ],
        ),
      ],
    );
  }
}
