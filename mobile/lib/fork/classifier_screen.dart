import 'package:flutter/material.dart';

import 'administration.dart';
import 'administration_page.dart';
import 'administration_service.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'strings/administration_strings.dart';

class ClassifierScreen extends StatefulWidget {
  final AdministrationService service;

  const ClassifierScreen({super.key, required this.service});

  @override
  State<ClassifierScreen> createState() => _ClassifierScreenState();
}

class _ClassifierScreenState extends State<ClassifierScreen>
    with ServerScreen, AdministrationPage<ClassifierScreen, List<ClassifierRule>> {
  @override
  Future<List<ClassifierRule>> fetch(String token) =>
      widget.service.fetchClassifierRules(accessToken: token);

  Future<void> _switch(ClassifierRule rule, bool isActive) async {
    var isMissing = false;
    await save(rule.id, (token) async {
      try {
        await _change(token, rule, isActive: isActive);
      } on ForkApiException catch (e) {
        if (e.errorCode != 'rule_missing') rethrow;
        isMissing = true;
      }
    });
    if (!isMissing || !mounted) return;

    final strings = AdministrationStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.addRuleQuestion(rule.name),
      explanation: strings.addRuleExplanation,
      action: strings.addRule,
    );
    if (!confirmed || !mounted) return;
    await save(
      rule.id,
      (token) => _change(token, rule, isActive: isActive, addsMissingRule: true),
    );
  }

  Future<void> _change(
    String token,
    ClassifierRule rule, {
    required bool isActive,
    bool addsMissingRule = false,
  }) async {
    final changed = await widget.service.switchClassifierRule(
      accessToken: token,
      id: rule.id,
      isActive: isActive,
      addsMissingRule: addsMissingRule,
    );
    show([
      for (final other in content ?? const <ClassifierRule>[])
        other.id == changed.id ? changed : other,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return buildPage(
      title: AdministrationStrings.of(context).classifier,
      slivers: (rules) => [
        RowSection(
          rows: [
            for (final rule in rules)
              SwitchListTile(
                title: BusySwitchTitle(rule.label, isBusy: isSavingKey(rule.id)),
                subtitle: Text(rule.hint),
                value: rule.isActive,
                onChanged: canSave ? (isActive) => _switch(rule, isActive) : null,
              ),
          ],
        ),
      ],
    );
  }
}
