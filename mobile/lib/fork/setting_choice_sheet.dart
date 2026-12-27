import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'account_settings.dart';
import 'list_page_parts.dart';
import 'sheet_body.dart';
import 'strings/account_settings_strings.dart';

/// Completes with null when dismissed.
Future<SettingChoice?> showSettingChoices(
  BuildContext context, {
  required String title,
  required List<SettingChoice> choices,
  required SettingChoice? selected,
}) =>
    showModalBottomSheet<SettingChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _SettingChoiceSheet(title: title, choices: choices, selected: selected),
    );

class _SettingChoiceSheet extends StatefulWidget {
  final String title;
  final List<SettingChoice> choices;
  final SettingChoice? selected;

  const _SettingChoiceSheet({required this.title, required this.choices, required this.selected});

  @override
  State<_SettingChoiceSheet> createState() => _SettingChoiceSheetState();
}

class _SettingChoiceSheetState extends State<_SettingChoiceSheet> {
  // About as many as fit without scrolling
  static const _maxWithoutSearch = 12;

  String _query = '';

  @override
  Widget build(BuildContext context) {
    final strings = AccountSettingsStrings.of(context);
    final isSearchable = widget.choices.length > _maxWithoutSearch;
    final visible = searchChoices(widget.choices, _query);

    return SheetBody(
      title: widget.title,
      fillsHeight: isSearchable,
      slivers: [
        SheetRows(
          count: visible.length,
          rowBuilder: (context, index) {
            final choice = visible[index];
            final isSelected = choice.value == widget.selected?.value;
            return ListTile(
              title: Text(choice.label),
              selected: isSelected,
              trailing: isSelected ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(context).pop(choice),
            );
          },
        ),
      ],
      children: [
        if (isSearchable)
          TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: strings.search,
            ),
            onChanged: (query) => setState(() => _query = query),
          ),
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: SureSpacing.xl),
            child: Text(strings.nothingFound, textAlign: TextAlign.center),
          ),
      ],
    );
  }
}

List<SettingChoice> searchChoices(List<SettingChoice> choices, String query) {
  final needle = query.trim().toLowerCase();
  return [
    for (final choice in choices)
      if ('${choice.value} ${choice.label}'.toLowerCase().contains(needle)) choice,
  ];
}
