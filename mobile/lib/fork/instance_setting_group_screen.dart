import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'administration.dart';
import 'administration_page.dart';
import 'administration_service.dart';
import 'busy.dart';
import 'decimal_text.dart';
import 'import_export_widgets.dart';
import 'invite_codes_screen.dart';
import 'list_page_parts.dart';
import 'setting_choice_sheet.dart';
import 'setting_text_form.dart';
import 'strings/account_settings_strings.dart';
import 'strings/administration_strings.dart';

class InstanceSettingGroupScreen extends StatefulWidget {
  final AdministrationService service;
  final String groupKey;
  final String title;

  const InstanceSettingGroupScreen({
    super.key,
    required this.service,
    required this.groupKey,
    required this.title,
  });

  @override
  State<InstanceSettingGroupScreen> createState() => _InstanceSettingGroupScreenState();
}

class _InstanceSettingGroupScreenState extends State<InstanceSettingGroupScreen>
    with ServerScreen, AdministrationPage<InstanceSettingGroupScreen, InstanceSettingGroup> {
  @override
  Future<InstanceSettingGroup> fetch(String token) =>
      widget.service.fetchInstanceSettingGroup(accessToken: token, group: widget.groupKey);

  Future<void> _apply(Future<InstanceSettingChange> request) async {
    final (:group, :notice) = await request;
    if (group != null) show(group);
    if (notice != null) showMessage(notice);
  }

  Future<void> _request(String token, InstanceSettingField field, Object value) => _apply(
        widget.service.changeInstanceSetting(
          accessToken: token,
          group: widget.groupKey,
          field: field.key,
          value: value,
        ),
      );

  Future<void> _change(InstanceSettingField field, Object value) =>
      save(field.key, (token) => _request(token, field, value));

  void _enter(InstanceSettingField field) {
    final isSecret = field.kind == InstanceSettingKind.secret;
    final hidesStored = isSecret && field.isPresent;
    final secretHint = AdministrationStrings.of(context).secretHint;
    final isNumber = const {InstanceSettingKind.number, InstanceSettingKind.decimal}
        .contains(field.kind);
    final hints = [if (field.hint case final hint?) hint, if (hidesStored) secretHint];
    unawaited(open<void>(
      (_) => SettingTextForm(
        title: field.label,
        texts: [
          SettingText(
            label: field.label,
            initial: _typed(field),
            hint: hints.isEmpty ? null : hints.join('\n'),
            placeholder: field.placeholder,
            kind: switch (field.kind) {
              InstanceSettingKind.secret => SettingTextKind.secret,
              _ when isNumber => SettingTextKind.number,
              _ => SettingTextKind.technical,
            },
          ),
        ],
        onSave: (entered) {
          final [text] = entered;
          // The server says what is wrong with something that is no number
          final value = isNumber ? parseDecimalInput(text) ?? text : text;
          return send(field.key, (token) => _request(token, field, value));
        },
      ),
    ));
  }

  static String _typed(InstanceSettingField field) {
    final isDecimal = field.kind == InstanceSettingKind.decimal && field.text.isNotEmpty;
    return isDecimal ? decimalInput(field.text) : field.text;
  }

  Future<void> _choose(InstanceSettingField field) async {
    final selected = field.choices.where((choice) => choice.value == field.text).firstOrNull;
    final chosen = await showSettingChoices(
      context,
      title: field.label,
      choices: field.choices,
      selected: selected,
    );
    if (chosen != null && chosen.value != selected?.value && mounted) {
      await _change(field, chosen.value);
    }
  }

  Future<void> _chooseTime(InstanceSettingField field) async {
    final [hour, minute] = [for (final part in field.text.split(':')) int.parse(part)];
    final chosen = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hour, minute: minute),
    );
    if (chosen == null || !mounted) return;
    String twoDigits(int part) => part.toString().padLeft(2, '0');
    final entered = '${twoDigits(chosen.hour)}:${twoDigits(chosen.minute)}';
    if (entered != field.text) await _change(field, entered);
  }

  Future<void> _remove(InstanceSettingField field) async {
    final strings = AdministrationStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.removeQuestion(field.label),
      explanation: strings.removeExplanation,
      action: strings.remove,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await save(
      field.key,
      (token) => _apply(widget.service.removeSecret(
        accessToken: token,
        group: widget.groupKey,
        field: field.key,
      )),
    );
  }

  Future<void> _run(InstanceSettingAction action) async {
    final confirmed = await confirmAction(
      context,
      title: action.confirmTitle,
      explanation: action.confirmBody,
      action: action.label,
      isDestructive: action.isDestructive,
    );
    if (!confirmed || !mounted) return;
    await save(
      action.key,
      (token) => _apply(widget.service.runAction(
        accessToken: token,
        group: widget.groupKey,
        action: action.key,
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AdministrationStrings.of(context);
    return buildPage(
      title: widget.title,
      slivers: (group) {
        final note = group.note;
        final rows = [
          for (final field in group.fields)
            if (field.kind != InstanceSettingKind.choices) _buildField(strings, field),
          if (group.takesInviteCodes)
            ListTile(
              title: Text(strings.inviteCodes),
              subtitle: Text(strings.inviteCodesSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unawaited(open<void>((_) => InviteCodesScreen(service: widget.service))),
            ),
          for (final action in group.actions) _buildAction(action),
        ];
        return [
          if (note != null)
            SliverToBoxAdapter(
              child: Padding(padding: const EdgeInsets.all(SureSpacing.xl), child: Text(note)),
            ),
          if (rows.isNotEmpty) RowSection(rows: rows),
          for (final field in group.fields)
            if (field.kind == InstanceSettingKind.choices)
              RowSection(title: field.label, rows: _buildChoices(strings, field)),
        ];
      },
    );
  }

  Widget _buildField(AdministrationStrings strings, InstanceSettingField field) {
    final isToggle = field.kind == InstanceSettingKind.toggle;
    final details = [
      if (!isToggle) _shown(strings, field),
      if (field.hint case final hint?) hint,
      if (field.isFixed) strings.fixed,
      if (field.kind == InstanceSettingKind.unknown) strings.onlyInBrowser,
    ];
    final subtitle = details.isEmpty ? null : Text(details.join('\n'));
    final canChange = canSave && !field.isFixed;
    if (isToggle) {
      return SwitchListTile(
        title: BusySwitchTitle(field.label, isBusy: isSavingKey(field.key)),
        subtitle: subtitle,
        value: field.isOn,
        onChanged: canChange ? (isOn) => _change(field, isOn) : null,
      );
    }

    final edit = switch (field.kind) {
      InstanceSettingKind.unknown => null,
      InstanceSettingKind.choice => () => unawaited(_choose(field)),
      InstanceSettingKind.time => () => unawaited(_chooseTime(field)),
      _ => () => _enter(field),
    };
    final isRemovable =
        field.kind == InstanceSettingKind.secret && field.isPresent && !field.isFixed;
    return ListTile(
      title: Text(field.label),
      subtitle: subtitle,
      trailing: switch (field) {
        _ when isSavingKey(field.key) => const BusySpinner(),
        _ when isRemovable => IconButton(
            tooltip: strings.remove,
            icon: const Icon(Icons.delete_outline),
            onPressed: canSave ? () => _remove(field) : null,
          ),
        _ when field.isFixed || edit == null => null,
        _ => const Icon(Icons.chevron_right),
      },
      onTap: canChange ? edit : null,
    );
  }

  String _shown(AdministrationStrings strings, InstanceSettingField field) {
    final chosen = field.choices.where((choice) => choice.value == field.text).firstOrNull;
    if (chosen != null) return chosen.label;
    if (field.kind == InstanceSettingKind.secret && field.isPresent) return strings.isSet;
    if (field.text.isNotEmpty) return _typed(field);

    final placeholder = field.placeholder;
    final hasDefault = field.kind == InstanceSettingKind.number && placeholder != null;
    return hasDefault ? strings.byDefault(placeholder) : AccountSettingsStrings.of(context).notSet;
  }

  List<Widget> _buildChoices(AdministrationStrings strings, InstanceSettingField field) {
    final hint = [
      if (field.hint case final hint?) hint,
      if (field.isFixed) strings.fixed,
    ].join('\n');
    return [
      if (hint.isNotEmpty) ListTile(subtitle: Text(hint)),
      for (final choice in field.choices)
        CheckboxListTile(
          title: Text(choice.label),
          subtitle: switch (field.hintOf(choice)) {
            final hint? => Text(hint),
            null => null,
          },
          value: field.chosen.contains(choice.value),
          onChanged: canSave && !field.isFixed
              ? (isChosen) => _change(field, [
                    ...field.chosen.where((value) => value != choice.value),
                    if (isChosen ?? false) choice.value,
                  ])
              : null,
        ),
    ];
  }

  Widget _buildAction(InstanceSettingAction action) {
    final hint = action.hint;
    return ListTile(
      title: Text(action.label),
      subtitle: hint == null ? null : Text(hint),
      trailing: isSavingKey(action.key) ? const BusySpinner() : const Icon(Icons.chevron_right),
      onTap: canSave ? () => _run(action) : null,
    );
  }
}
