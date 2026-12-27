import 'dart:async';

import 'package:flutter/material.dart';

import 'administration.dart';
import 'administration_page.dart';
import 'administration_service.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'setting_text_form.dart';
import 'strings/administration_strings.dart';

class AiPromptsScreen extends StatefulWidget {
  final AdministrationService service;

  const AiPromptsScreen({super.key, required this.service});

  @override
  State<AiPromptsScreen> createState() => _AiPromptsScreenState();
}

class _AiPromptsScreenState extends State<AiPromptsScreen>
    with ServerScreen, AdministrationPage<AiPromptsScreen, AiPrompts> {
  @override
  Future<AiPrompts> fetch(String token) => widget.service.fetchPrompts(accessToken: token);

  Future<void> _change(String token, AiPrompt prompt, String text) async {
    final changed = await widget.service.changePrompt(
      accessToken: token,
      key: prompt.key,
      text: text,
    );
    final shown = content;
    if (shown == null) return;
    show((
      maxLength: shown.maxLength,
      prompts: [for (final other in shown.prompts) other.key == changed.key ? changed : other],
    ));
  }

  void _edit(AiPrompt prompt, int maxLength) {
    final hint = AdministrationStrings.of(context).promptWarning;
    unawaited(open<void>(
      (_) => SettingTextForm(
        title: prompt.name,
        texts: [
          SettingText(
            label: prompt.title,
            initial: prompt.text,
            hint: hint,
            kind: SettingTextKind.long,
            maxLength: maxLength,
          ),
        ],
        onSave: (entered) =>
            send(prompt.key, (token) => _change(token, prompt, entered.single)),
      ),
    ));
  }

  Future<void> _reset(AiPrompt prompt) async {
    final strings = AdministrationStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.resetPromptQuestion,
      explanation: strings.resetPromptExplanation,
      action: strings.resetPrompt,
      isDestructive: true,
    );
    if (confirmed && mounted) await save(prompt.key, (token) => _change(token, prompt, ''));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AdministrationStrings.of(context);
    return buildPage(
      title: strings.prompts,
      slivers: (content) => [
        RowSection(
          rows: [
            for (final prompt in content.prompts)
              ListTile(
                title: Text(prompt.name),
                subtitle: Text([
                  prompt.subtitle,
                  prompt.isCustom ? strings.customPrompt : strings.defaultPrompt,
                  if (prompt.warning case final warning?) warning,
                ].join('\n')),
                trailing: prompt.isCustom
                    ? IconButton(
                        tooltip: strings.resetPrompt,
                        icon: const Icon(Icons.restart_alt),
                        onPressed: canSave ? () => _reset(prompt) : null,
                      )
                    : const Icon(Icons.chevron_right),
                onTap: canSave ? () => _edit(prompt, content.maxLength) : null,
              ),
          ],
        ),
      ],
    );
  }
}
