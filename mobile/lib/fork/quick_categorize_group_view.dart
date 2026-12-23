import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/category.dart' as models;
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'category_avatar.dart';
import 'device_locale.dart';
import 'minor_units.dart';
import 'quick_categorize_service.dart';
import 'system_bar_inset.dart';
import 'strings/quick_categorize_strings.dart';

/// One group with its rule option and a checkbox for each transaction.
class CategorizeGroupView extends StatelessWidget {
  final CategorizeGroup group;
  final Set<String> selectedIds;
  final bool offersRule;
  final bool createsRule;

  /// Whether the user asked for the same rule before.
  final bool isRuleRequested;
  final ValueChanged<String>? onToggle;
  final ValueChanged<Set<String>>? onSelect;
  final ValueChanged<bool>? onCreatesRuleChanged;
  final VoidCallback? onChangeRuleText;

  const CategorizeGroupView({
    super.key,
    required this.group,
    required this.selectedIds,
    required this.offersRule,
    required this.createsRule,
    required this.isRuleRequested,
    required this.onToggle,
    required this.onSelect,
    required this.onCreatesRuleChanged,
    required this.onChangeRuleText,
  });

  @override
  Widget build(BuildContext context) {
    final transactions = group.transactions;
    return CustomScrollView(
      slivers: [
        SliverList.list(
          children: [
            _GroupHeader(group: group),
            if (offersRule)
              _RuleOption(
                group: group,
                isOn: createsRule,
                isRequested: isRuleRequested,
                onChanged: onCreatesRuleChanged,
                onChangeText: onChangeRuleText,
              ),
            _SelectionRow(group: group, selectedIds: selectedIds, onSelect: onSelect),
          ],
        ),
        SliverList.builder(
          itemCount: transactions.length,
          itemBuilder: (_, index) {
            final transaction = transactions[index];
            final toggle = onToggle;
            return _TransactionRow(
              transaction: transaction,
              isSelected: selectedIds.contains(transaction.id),
              onToggle: toggle == null ? null : () => toggle(transaction.id),
            );
          },
        ),
        const SliverPadding(padding: EdgeInsets.only(bottom: SureSpacing.xl)),
      ],
    );
  }
}

class _GroupHeader extends StatelessWidget {
  final CategorizeGroup group;

  const _GroupHeader({required this.group});

  @override
  Widget build(BuildContext context) {
    final strings = QuickCategorizeStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final hidden = context.watch<PrivacyProvider>().hidden;
    final secondary = TextStyle(color: SureColors.of(context).palette.textSecondary);
    final totals = [
      for (final MapEntry(key: currency, value: cents) in group.totals.entries)
        MoneyMasker.mask(formatMinorUnits(cents, currency), hidden: hidden),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl, vertical: SureSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(group.name, style: textTheme.titleLarge),
          const SizedBox(height: SureSpacing.xs),
          Text(
            [
              strings.type(isIncome: group.isIncome),
              strings.transactionCount(group.totalCount),
              ...totals,
            ].join(' · '),
            style: secondary,
          ),
          if (group.notShownCount > 0)
            Text(strings.newestOnly(group.transactions.length), style: secondary),
        ],
      ),
    );
  }
}

class _RuleOption extends StatelessWidget {
  final CategorizeGroup group;
  final bool isOn;
  final bool isRequested;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onChangeText;

  const _RuleOption({
    required this.group,
    required this.isOn,
    required this.isRequested,
    required this.onChanged,
    required this.onChangeText,
  });

  @override
  Widget build(BuildContext context) {
    final strings = QuickCategorizeStrings.of(context);
    final warning = TextStyle(color: Theme.of(context).colorScheme.error);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          title: Text(strings.createRule),
          subtitle: Text(strings.ruleExplanation(group.ruleText, isIncome: group.isIncome)),
          value: isOn,
          onChanged: onChanged,
        ),
        if (isRequested)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl),
            child: Text(strings.ruleRequested),
          ),
        if (isOn && !group.isFoundByRule)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl),
            child: Text(strings.ruleFindsNone(group.ruleText), style: warning),
          ),
        if (isOn)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xs),
            child: TextButton.icon(
              onPressed: onChangeText,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(strings.changeRuleText),
            ),
          ),
      ],
    );
  }
}

class _SelectionRow extends StatelessWidget {
  final CategorizeGroup group;
  final Set<String> selectedIds;
  final ValueChanged<Set<String>>? onSelect;

  const _SelectionRow({required this.group, required this.selectedIds, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final strings = QuickCategorizeStrings.of(context);
    final shownCount = group.transactions.length;
    final isAllSelected = selectedIds.length == shownCount;
    final select = onSelect;

    return Padding(
      padding: const EdgeInsets.only(left: SureSpacing.xl, right: SureSpacing.xs),
      child: Row(
        children: [
          Expanded(child: Text(strings.selected(selectedIds.length, shownCount))),
          TextButton(
            onPressed: select == null ? null : () => select(isAllSelected ? const {} : group.ids),
            child: Text(isAllSelected ? strings.selectNone : strings.selectAll),
          ),
        ],
      ),
    );
  }
}

class _TransactionRow extends StatelessWidget {
  final GroupedTransaction transaction;
  final bool isSelected;
  final VoidCallback? onToggle;

  const _TransactionRow({
    required this.transaction,
    required this.isSelected,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final hidden = context.watch<PrivacyProvider>().hidden;
    final toggle = onToggle;
    final date = DateTime.tryParse(transaction.date);
    final amount = formatMinorUnits(-transaction.amountCents, transaction.currency);

    return CheckboxListTile(
      controlAffinity: ListTileControlAffinity.leading,
      value: isSelected,
      onChanged: toggle == null ? null : (_) => toggle(),
      title: Text(transaction.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          date == null ? transaction.date : DateFormat.yMMMd(deviceLocale).format(date),
          transaction.accountName,
        ].where((part) => part.isNotEmpty).join(' · '),
      ),
      secondary: Text(
        MoneyMasker.mask(amount, hidden: hidden),
        style: SureMoney.tabular(Theme.of(context).textTheme.bodyMedium),
      ),
    );
  }
}

/// Assigning a category goes on to the next group, and so does skipping.
class CategorizeActions extends StatelessWidget {
  final List<models.Category> recentCategories;
  final ValueChanged<models.Category>? onAssign;
  final VoidCallback? onChooseCategory;
  final VoidCallback? onSkip;

  const CategorizeActions({
    super.key,
    required this.recentCategories,
    required this.onAssign,
    required this.onChooseCategory,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    final strings = QuickCategorizeStrings.of(context);
    final assign = onAssign;

    return Material(
      elevation: 4,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(SureSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (recentCategories.isNotEmpty) ...[
                Text(strings.recentCategories, style: Theme.of(context).textTheme.labelMedium),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final category in recentCategories)
                        Padding(
                          padding: const EdgeInsets.only(right: SureSpacing.md),
                          child: ActionChip(
                            avatar: CategoryAvatar(category: category, size: 24),
                            label: Text(category.displayName),
                            onPressed: assign == null ? null : () => assign(category),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              Row(
                children: [
                  TextButton(onPressed: onSkip, child: Text(strings.skip)),
                  const SizedBox(width: SureSpacing.md),
                  Expanded(
                    child: FilledButton(
                      onPressed: onChooseCategory,
                      child: Text(strings.chooseCategory),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fills the screen when there is no group to show.
class CategorizeNotice extends StatelessWidget {
  final IconData? icon;
  final String? title;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  const CategorizeNotice({
    super.key,
    this.icon,
    this.title,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    final title = this.title;
    final actionLabel = this.actionLabel;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(SureSpacing.huge).aboveSystemBar(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) Icon(icon, size: 48, color: SureColors.of(context).palette.success),
            if (title != null) ...[
              const SizedBox(height: SureSpacing.lg),
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: SureSpacing.xs),
            ],
            Text(text, textAlign: TextAlign.center),
            if (actionLabel != null) ...[
              const SizedBox(height: SureSpacing.xl),
              OutlinedButton(onPressed: onAction, child: Text(actionLabel)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Completes with null when dismissed.
Future<String?> askForRuleText(BuildContext context, {required String current}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _RuleTextDialog(current: current),
  );
}

class _RuleTextDialog extends StatefulWidget {
  final String current;

  const _RuleTextDialog({required this.current});

  @override
  State<_RuleTextDialog> createState() => _RuleTextDialogState();
}

class _RuleTextDialogState extends State<_RuleTextDialog> {
  late final _controller = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// A second tap while the dialog closes would close the screen below it.
  void _close([String? text]) {
    final isOpen = ModalRoute.of(context)?.isCurrent ?? false;
    if (isOpen) Navigator.of(context).pop(text);
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isNotEmpty) _close(text);
  }

  @override
  Widget build(BuildContext context) {
    final strings = QuickCategorizeStrings.of(context);
    return AlertDialog(
      title: Text(strings.changeRuleText),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(labelText: strings.ruleTextLabel),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: _close,
          child: Text(AppLocalizations.of(context).commonCancel),
        ),
        TextButton(onPressed: _submit, child: Text(strings.showMatches)),
      ],
    );
  }
}
