import 'dart:async';

import 'package:flutter/material.dart';

import 'administration.dart';
import 'administration_page.dart';
import 'administration_service.dart';
import 'ai_prompts_screen.dart';
import 'ai_usage_screen.dart';
import 'classifier_screen.dart';
import 'import_export_widgets.dart';
import 'instance_settings_screen.dart';
import 'list_page_parts.dart';
import 'open_link.dart';
import 'strings/administration_strings.dart';
import 'strings/security_strings.dart';

/// Leads to what the user may do with the AI and the server, here or in the browser.
class ServerPagesScreen extends StatefulWidget {
  final AdministrationService? service;
  final OpenLink openLink;

  const ServerPagesScreen({super.key, this.service, this.openLink = openLinkOutside});

  @override
  State<ServerPagesScreen> createState() => _ServerPagesScreenState();
}

class _ServerPagesScreenState extends State<ServerPagesScreen>
    with ServerScreen, AdministrationPage<ServerPagesScreen, List<WebSettingsPage>> {
  /// The page with the classifier's many settings, of which the app has two.
  static const _classifier = 'classifier';

  /// The page that has only the passkeys that this app does not.
  static const _security = 'security';

  late final _service = widget.service ?? AdministrationService();

  @override
  Future<List<WebSettingsPage>> fetch(String token) => _service.fetchWebPages(accessToken: token);

  @override
  Widget build(BuildContext context) {
    final strings = AdministrationStrings.of(context);
    final screens = {
      'ai_prompts': (
        Icons.chat_outlined,
        strings.prompts,
        strings.promptsSubtitle,
        (_) => AiPromptsScreen(service: _service),
      ),
      _classifier: (
        Icons.auto_awesome_outlined,
        strings.classifier,
        strings.classifierSubtitle,
        (_) => ClassifierScreen(service: _service),
      ),
      'llm_usage': (
        Icons.insights,
        strings.usage,
        strings.usageSubtitle,
        (_) => AiUsageScreen(service: _service),
      ),
      'self_hosting': (
        Icons.dns_outlined,
        strings.selfHosting,
        strings.selfHostingSubtitle,
        (_) => InstanceSettingsScreen(service: _service),
      ),
    };

    final browserTitles = {
      _classifier: strings.tuneClassifier,
      _security: SecurityStrings.of(context).passkeys,
    };

    return buildPage(
      title: strings.server,
      slivers: (pages) {
        final keys = {for (final page in pages) page.key};
        final inApp = [
          for (final MapEntry(:key, value: (icon, title, subtitle, screen)) in screens.entries)
            if (keys.contains(key))
              ListTile(
                leading: Icon(icon),
                title: Text(title),
                subtitle: Text(subtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(open<void>(screen)),
              ),
        ];
        return [
          if (inApp.isNotEmpty) RowSection(title: strings.inApp, rows: inApp),
          RowSection(
            title: strings.inBrowser,
            rows: [
              for (final page in pages)
                if (page.key == _classifier || !screens.containsKey(page.key))
                  ListTile(
                    title: Text(browserTitles[page.key] ?? page.label),
                    trailing: Icon(Icons.open_in_new, semanticLabel: strings.opensBrowser),
                    onTap: () =>
                        openPage(widget.openLink, AdministrationService.webPage(page.path)),
                  ),
            ],
          ),
        ];
      },
    );
  }
}
