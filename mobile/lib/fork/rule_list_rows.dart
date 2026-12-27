import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../widgets/sure_card.dart';
import 'busy.dart';
import 'list_page_parts.dart';
import 'rule_descriptions.dart';
import 'rule_runs_screen.dart';
import 'strings/rule_strings.dart';
import 'transaction_rule.dart';

/// What to call a rule, which may have no name.
String ruleTitle(TransactionRule rule, RuleStrings strings) =>
    rule.name ?? strings.describeActions(rule) ?? strings.unnamedRule;

/// [list] after a drag, with the positions as a reorderable list tells them:
/// [to] still counts the moved entry.
List<T> movedInList<T>(List<T> list, int from, int to) {
  final target = to > from ? to - 1 : to;
  final others = [...list.take(from), ...list.skip(from + 1)];
  return [...others.take(target), list[from], ...others.skip(target)];
}

class RuleCard extends StatelessWidget {
  final Widget child;

  const RuleCard({super.key, required this.child});

  @override
  Widget build(BuildContext context) =>
      SureCard(margin: pageCardMargin, padding: EdgeInsets.zero, child: child);
}

enum _RuleAction { edit, run, delete }

class RuleRow extends StatelessWidget {
  final TransactionRule rule;
  final RuleRun? lastRun;
  final bool hasMenu;
  final bool isEnabled;
  final bool isChanging;
  final ValueChanged<bool> onSwitched;
  final VoidCallback onEdit;
  final VoidCallback onRun;
  final VoidCallback onDelete;

  const RuleRow({
    super.key,
    required this.rule,
    required this.lastRun,
    required this.hasMenu,
    required this.isEnabled,
    required this.isChanging,
    required this.onSwitched,
    required this.onEdit,
    required this.onRun,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    final title = ruleTitle(rule, strings);
    return ListTile(
      contentPadding: const EdgeInsets.only(left: SureSpacing.xl, right: SureSpacing.xs),
      title: Text(title),
      subtitle: _RuleSummary(rule: rule, lastRun: lastRun),
      onTap: isEnabled ? onEdit : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            label: strings.switchLabel(title),
            child: Switch(value: rule.isActive, onChanged: isEnabled ? onSwitched : null),
          ),
          if (hasMenu)
            PopupMenuButton<_RuleAction>(
              enabled: isEnabled,
              icon: isChanging ? const BusySpinner() : null,
              onSelected: (action) => switch (action) {
                _RuleAction.edit => onEdit(),
                _RuleAction.run => onRun(),
                _RuleAction.delete => onDelete(),
              },
              itemBuilder: (context) => [
                PopupMenuItem(value: _RuleAction.edit, child: Text(strings.edit)),
                PopupMenuItem(value: _RuleAction.run, child: Text(strings.run)),
                PopupMenuItem(
                  value: _RuleAction.delete,
                  child: Text(AppLocalizations.of(context).commonDelete),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _RuleSummary extends StatelessWidget {
  final TransactionRule rule;
  final RuleRun? lastRun;

  const _RuleSummary({required this.rule, required this.lastRun});

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final conditions = strings.describeConditions(rule, hideAmounts: hideAmounts);
    final actions = strings.describeActions(rule);
    final flags = [
      if (rule.stopsProcessing) strings.stops,
      if (rule.appliesImmediately) strings.immediate,
    ];
    final run = lastRun;
    final ranAt = run?.executedAt;
    final hasFailed = run?.hasFailed ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (conditions != null)
          Text(
            '${strings.ifTitle}: $conditions',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        // Without a name it is the title already
        if (actions != null && rule.name != null)
          Text(
            '${strings.thenTitle}: $actions',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        if (flags.isNotEmpty) Text(flags.join(' · ')),
        if (run != null && ranAt != null)
          Text(
            strings.lastRun(formatRunTime(ranAt), describeRunOutcome(run, strings)),
            style: hasFailed
                ? TextStyle(color: SureColors.of(context).palette.destructive)
                : null,
          ),
      ],
    );
  }
}

enum _GroupAction { switchOn, switchOff, rename, delete }

class RuleGroupRows extends StatelessWidget {
  final RuleListItem item;
  final bool hasMenu;
  final bool isEnabled;
  final bool isChanging;
  final ValueChanged<bool> onSwitched;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final List<Widget> rows;

  const RuleGroupRows({
    super.key,
    required this.item,
    required this.hasMenu,
    required this.isEnabled,
    required this.isChanging,
    required this.onSwitched,
    required this.onRename,
    required this.onDelete,
    required this.rows,
  });

  Widget _menu(RuleStrings strings) => PopupMenuButton<_GroupAction>(
        enabled: isEnabled,
        icon: isChanging ? const BusySpinner() : null,
        onSelected: (action) => switch (action) {
          _GroupAction.switchOn => onSwitched(true),
          _GroupAction.switchOff => onSwitched(false),
          _GroupAction.rename => onRename(),
          _GroupAction.delete => onDelete(),
        },
        itemBuilder: (_) => [
          if (item.rules.isNotEmpty) ...[
            PopupMenuItem(value: _GroupAction.switchOn, child: Text(strings.switchGroupOn)),
            PopupMenuItem(value: _GroupAction.switchOff, child: Text(strings.switchGroupOff)),
          ],
          PopupMenuItem(value: _GroupAction.rename, child: Text(strings.renameGroup)),
          PopupMenuItem(value: _GroupAction.delete, child: Text(strings.deleteGroup)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    return ExpansionTile(
      controlAffinity: ListTileControlAffinity.leading,
      initiallyExpanded: true,
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.only(left: SureSpacing.xl, right: SureSpacing.xs),
      title: Text(item.group?.name ?? ''),
      subtitle: Text(_groupSummary(item, strings)),
      trailing: hasMenu ? _menu(strings) : null,
      children: [
        if (rows.isEmpty) ListTile(title: Text(strings.emptyGroup)),
        for (final row in rows) ...[const Divider(height: 1), row],
      ],
    );
  }
}

String _groupSummary(RuleListItem item, RuleStrings strings) => strings.groupSummary(
      item.rules.length,
      item.rules.where((rule) => !rule.isActive).length,
    );

/// The list with a handle on every row. The positions are those of [movedInList].
class RuleSortingList extends StatelessWidget {
  final List<RuleListItem> items;
  final bool isEnabled;
  final void Function(int from, int to) onMoved;
  final void Function(RuleListItem item, int from, int to) onMovedInGroup;

  const RuleSortingList({
    super.key,
    required this.items,
    required this.isEnabled,
    required this.onMoved,
    required this.onMovedInGroup,
  });

  @override
  Widget build(BuildContext context) {
    return SliverReorderableList(
      itemCount: items.length,
      onReorder: onMoved,
      proxyDecorator: _liftedRow,
      itemBuilder: (context, index) {
        final item = items[index];
        return RuleCard(key: ValueKey(item.key), child: _item(context, item, index));
      },
    );
  }

  Widget _item(BuildContext context, RuleListItem item, int index) {
    final strings = RuleStrings.of(context);
    final group = item.group;
    if (group == null) {
      return _SortingRow(
        title: ruleTitle(item.rules.single, strings),
        index: index,
        isEnabled: isEnabled,
      );
    }
    return Column(
      children: [
        _SortingRow(
          title: group.name,
          subtitle: _groupSummary(item, strings),
          index: index,
          isEnabled: isEnabled,
        ),
        ReorderableListView.builder(
          shrinkWrap: true,
          primary: false,
          padding: const EdgeInsets.only(left: SureSpacing.xl),
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: item.rules.length,
          onReorder: (from, to) => onMovedInGroup(item, from, to),
          proxyDecorator: _liftedRow,
          itemBuilder: (_, ruleIndex) => _SortingRow(
            key: ValueKey(item.rules[ruleIndex].id),
            title: ruleTitle(item.rules[ruleIndex], strings),
            index: ruleIndex,
            isEnabled: isEnabled,
          ),
        ),
      ],
    );
  }

  static Widget _liftedRow(Widget child, int index, Animation<double> animation) =>
      Material(type: MaterialType.transparency, child: child);
}

class _SortingRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final int index;
  final bool isEnabled;

  const _SortingRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.index,
    required this.isEnabled,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return ListTile(
      contentPadding: const EdgeInsets.only(left: SureSpacing.xl, right: SureSpacing.xs),
      title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: ReorderableDragStartListener(
        index: index,
        enabled: isEnabled,
        child: SizedBox.square(
          dimension: kMinInteractiveDimension,
          child: Icon(
            Icons.drag_handle,
            semanticLabel: RuleStrings.of(context).move(title),
          ),
        ),
      ),
    );
  }
}
