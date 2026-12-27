import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/category.dart' as models;
import '../providers/categories_provider.dart';
import 'category_field.dart';
import 'category_picker_sheet.dart';
import 'category_source.dart';
import 'list_page_parts.dart';
import 'managed_merchant.dart';
import 'merchant_cache.dart';
import 'merchant_picker_sheet.dart';
import 'recurring_form_fields.dart';
import 'rule_options.dart';
import 'sheet_body.dart';
import 'strings/rule_strings.dart';
import 'tag_creation.dart';
import 'tag_picker_sheet.dart';

const _categoryParts = {'transaction_category', 'set_transaction_category'};
const _merchantParts = {'transaction_merchant', 'set_transaction_merchant'};

/// Picks one of the [choices] for a part of a rule of this [partType], with the
/// sheet the app has for such choices.
class RuleChoiceField extends StatelessWidget {
  final String partType;
  final String label;
  final List<RuleChoice> choices;
  final RuleChoice? chosen;
  final ValueChanged<RuleChoice> onPicked;
  final String? error;

  const RuleChoiceField({
    super.key,
    required this.partType,
    required this.label,
    required this.choices,
    required this.chosen,
    required this.onPicked,
    required this.error,
  });

  Future<void> _pick(BuildContext context) async {
    final picked = await showModalBottomSheet<RuleChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _ChoiceSheet(title: label, choices: choices, chosen: chosen),
    );
    if (picked != null && context.mounted) onPicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    if (_categoryParts.contains(partType)) {
      return RuleCategoryField(
        choices: choices,
        chosen: chosen,
        onPicked: (category) {
          if (category != null) onPicked(category);
        },
        error: error,
      );
    }
    if (_merchantParts.contains(partType)) {
      return RuleMerchantField(
        choices: choices,
        chosen: chosen,
        onPicked: onPicked,
        error: error,
      );
    }
    return RecurringTapField(
      label: label,
      text: chosen?.label ?? RuleStrings.of(context).choose,
      icon: Icons.arrow_drop_down,
      onTap: () => _pick(context),
      error: error,
    );
  }
}

class _ChoiceSheet extends StatefulWidget {
  final String title;
  final List<RuleChoice> choices;
  final RuleChoice? chosen;

  const _ChoiceSheet({required this.title, required this.choices, required this.chosen});

  @override
  State<_ChoiceSheet> createState() => _ChoiceSheetState();
}

class _ChoiceSheetState extends State<_ChoiceSheet> {
  static const _mostWithoutSearch = 8;

  String _query = '';

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    final needle = _query.trim().toLowerCase();
    final visible =
        widget.choices.where((choice) => choice.label.toLowerCase().contains(needle)).toList();

    return SheetBody(
      title: widget.title,
      slivers: [
        SheetRows(
          count: visible.length,
          rowBuilder: (context, index) {
            final choice = visible[index];
            final isChosen = choice.value == widget.chosen?.value;
            return ListTile(
              title: Text(choice.label),
              selected: isChosen,
              trailing: isChosen ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(context).pop(choice),
            );
          },
        ),
      ],
      children: [
        if (widget.choices.length > _mostWithoutSearch)
          TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: strings.search,
            ),
            onChanged: (query) => setState(() => _query = query),
          ),
        if (visible.isEmpty) Text(strings.nothingFound, textAlign: TextAlign.center),
      ],
    );
  }
}

class RuleCategoryField extends StatelessWidget {
  final List<RuleChoice> choices;
  final RuleChoice? chosen;

  /// What it means to choose none. Without it one has to be chosen.
  final String? noneLabel;

  /// Gets null for none.
  final ValueChanged<RuleChoice?> onPicked;
  final String? error;

  const RuleCategoryField({
    super.key,
    required this.choices,
    required this.chosen,
    this.noneLabel,
    required this.onPicked,
    this.error,
  });

  /// The choices with the icons and colors this phone knows.
  List<models.Category> _categories(BuildContext context) {
    final known = {
      for (final category in knownCategories(context.read<CategoriesProvider>()))
        category.id: category,
    };
    return [
      for (final choice in choices)
        known[choice.value] ?? models.Category(id: choice.value, name: choice.label),
    ];
  }

  Future<void> _pick(BuildContext context) async {
    final choice = await showCategoryPicker(
      context,
      categories: _categories(context),
      selectedCategoryId: chosen?.value,
      offersUncategorized: noneLabel != null,
      offersNew: false,
    );
    if (choice == null || !context.mounted) return;
    final category = choice.category;
    onPicked(category == null ? null : RuleChoice(category.id, category.displayName));
  }

  @override
  Widget build(BuildContext context) {
    final category = _categories(context).where((c) => c.id == chosen?.value).firstOrNull;
    return CategoryField(
      label: RuleStrings.of(context).category,
      category: category,
      noneLabel: noneLabel,
      unknownName: category == null ? chosen?.label : null,
      onTap: () => _pick(context),
      error: error,
    );
  }
}

class RuleMerchantField extends StatelessWidget {
  final List<RuleChoice> choices;
  final RuleChoice? chosen;
  final ValueChanged<RuleChoice> onPicked;

  /// Null when a merchant is required.
  final VoidCallback? onRemoved;
  final String? error;

  const RuleMerchantField({
    super.key,
    required this.choices,
    required this.chosen,
    required this.onPicked,
    this.onRemoved,
    this.error,
  });

  Future<void> _pick(BuildContext context) async {
    final merchants = [
      for (final choice in choices)
        MerchantCache.instance.find(choice.value) ??
            ManagedMerchant(id: choice.value, name: choice.label),
    ];
    final picked = await showMerchantPicker(context, merchants: () => merchants);
    if (picked != null && context.mounted) onPicked(RuleChoice(picked.id, picked.name));
  }

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    final canRemove = onRemoved != null && chosen != null;
    return RecurringTapField(
      label: strings.merchant,
      text: chosen?.label ?? (onRemoved == null ? strings.choose : strings.noMerchant),
      leadingIcon: Icons.storefront,
      icon: Icons.arrow_drop_down,
      onTap: () => _pick(context),
      trailing: canRemove
          ? IconButton(
              icon: const Icon(Icons.clear),
              tooltip: strings.remove,
              onPressed: onRemoved,
            )
          : null,
      error: error,
    );
  }
}

class RuleTagsField extends StatelessWidget {
  final List<RuleChoice> choices;
  final List<RuleChoice> chosen;
  final ValueChanged<List<RuleChoice>> onPicked;
  final String? error;

  const RuleTagsField({
    super.key,
    required this.choices,
    required this.chosen,
    required this.onPicked,
    this.error,
  });

  Future<void> _pick(BuildContext context) async {
    final created = <String, String>{};
    final offered = {for (final tag in [...chosen, ...choices]) tag.value: tag.label};
    final pickedIds = await showTagPicker(
      context,
      tagNamesById: offered,
      selectedIds: {for (final tag in chosen) tag.value},
      onNewTag: (onCreated) => openNewTagForm(
        context,
        onCreated: (tag) {
          created[tag.id] = tag.name;
          onCreated(tag);
        },
      ),
    );
    if (pickedIds == null || !context.mounted) return;
    final names = {...offered, ...created};
    onPicked([for (final id in pickedIds) RuleChoice(id, names[id] ?? '')]);
  }

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    return RecurringTapField(
      label: strings.tags,
      text: chosen.isEmpty ? strings.noTags : chosen.map((tag) => tag.label).join(', '),
      leadingIcon: Icons.sell_outlined,
      icon: Icons.arrow_drop_down,
      onTap: () => _pick(context),
      error: error,
    );
  }
}
