import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/category.dart' as models;
import '../utils/amount_parser.dart';
import '../widgets/money_text.dart';
import '../widgets/sure_chip.dart';
import 'category_filter_tiles.dart';
import 'device_locale.dart';
import 'strings/transaction_filter_strings.dart';
import 'transaction_filter.dart';

/// Names for the ids a filter holds, so chips and the sheet can label them.
class FilterOptions {
  final Map<String, String> accountNamesById;
  final List<models.Category> categories;
  final Map<String, String> tagNamesById;

  /// The largest amount among the transactions, bounding the amount slider.
  final double amountCeiling;

  const FilterOptions({
    required this.accountNamesById,
    required this.categories,
    required this.tagNamesById,
    this.amountCeiling = 0,
  });

  String groupLabel(BuildContext context, TransactionFilter filter, FilterGroup group) {
    final strings = TransactionFilterStrings.of(context);
    return switch (group) {
      FilterGroup.date => _dateLabel(filter.date, strings),
      FilterGroup.accounts => _oneOrCount(
          filter.accountIds,
          accountNamesById,
          strings.accountCount,
        ),
      FilterGroup.categories => _oneOrCount(
          filter.categoryIds,
          _categoryNamesById(strings),
          strings.categoryCount,
        ),
      FilterGroup.type => [
          for (final type in TransactionType.values)
            if (filter.types.contains(type)) typeLabel(type, strings),
        ].join(', '),
      FilterGroup.amount => _amountLabel(filter.minAmount, filter.maxAmount),
      FilterGroup.tags => _oneOrCount(filter.tagIds, tagNamesById, strings.tagCount),
      FilterGroup.pending => strings.pendingOnly,
    };
  }

  Map<String, String> _categoryNamesById(TransactionFilterStrings strings) => {
        TransactionFilter.uncategorizedId: strings.uncategorized,
        for (final category in categories) category.id: category.displayName,
      };

  static String _oneOrCount(
    Set<String> ids,
    Map<String, String> namesById,
    String Function(int) count,
  ) {
    if (ids.length != 1) return count(ids.length);
    return namesById[ids.first] ?? count(1);
  }

  static String _dateLabel(DateFilter? date, TransactionFilterStrings strings) {
    if (date == null) return '';
    if (date.preset != DatePreset.custom) return datePresetLabel(date.preset, strings);

    final format = DateFormat.MMMd(deviceLocale);
    return '${format.format(date.range.start)} – ${format.format(date.range.end)}';
  }

  static String _amountLabel(double? min, double? max) {
    final format = NumberFormat.decimalPattern(deviceLocale);
    if (min != null && max != null) return '${format.format(min)}–${format.format(max)}';
    if (min != null) return '≥ ${format.format(min)}';
    if (max != null) return '≤ ${format.format(max)}';
    return '';
  }
}

String datePresetLabel(DatePreset preset, TransactionFilterStrings strings) => switch (preset) {
      DatePreset.thisMonth => strings.thisMonth,
      DatePreset.lastMonth => strings.lastMonth,
      DatePreset.last30Days => strings.last30Days,
      DatePreset.thisYear => strings.thisYear,
      DatePreset.custom => strings.customRange,
    };

String typeLabel(TransactionType type, TransactionFilterStrings strings) => switch (type) {
      TransactionType.income => strings.income,
      TransactionType.expense => strings.expense,
      TransactionType.transfer => strings.transfer,
    };

Future<TransactionFilter?> showTransactionFilterSheet(
  BuildContext context, {
  required TransactionFilter current,
  required FilterOptions options,
}) {
  return showModalBottomSheet<TransactionFilter>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _TransactionFilterSheet(current: current, options: options),
  );
}

class _TransactionFilterSheet extends StatefulWidget {
  final TransactionFilter current;
  final FilterOptions options;

  const _TransactionFilterSheet({required this.current, required this.options});

  @override
  State<_TransactionFilterSheet> createState() => _TransactionFilterSheetState();
}

class _TransactionFilterSheetState extends State<_TransactionFilterSheet> {
  late DateFilter? _date = widget.current.date;
  late Set<String> _accountIds = widget.current.accountIds;
  late Set<String> _categoryIds = widget.current.categoryIds;
  late bool _includeSubcategories = widget.current.includeSubcategories;
  late Set<TransactionType> _types = widget.current.types;
  late Set<String> _tagIds = widget.current.tagIds;
  late bool _pendingOnly = widget.current.pendingOnly;
  late final _minController = TextEditingController(text: _amountText(widget.current.minAmount));
  late final _maxController = TextEditingController(text: _amountText(widget.current.maxAmount));

  @override
  void dispose() {
    _minController.dispose();
    _maxController.dispose();
    super.dispose();
  }

  static String _amountText(double? amount) =>
      amount == null ? '' : NumberFormat.decimalPattern(deviceLocale).format(amount);

  double? _parseAmount(String text) {
    if (text.trim().isEmpty) return null;
    try {
      return AmountParser.parse(text, locale: deviceLocale).value.abs();
    } on FormatException {
      return null;
    }
  }

  static Set<T> _toggled<T>(Set<T> selection, T value) {
    if (selection.contains(value)) return selection.difference({value});
    return {...selection, value};
  }

  TransactionFilter _draft() => TransactionFilter(
        date: _date,
        accountIds: _accountIds,
        categoryIds: _categoryIds,
        includeSubcategories: _includeSubcategories,
        types: _types,
        minAmount: _parseAmount(_minController.text),
        maxAmount: _parseAmount(_maxController.text),
        tagIds: _tagIds,
        pendingOnly: _pendingOnly,
      );

  Future<void> _selectPreset(DatePreset preset) async {
    final isAlreadySelected = _date?.preset == preset;
    if (isAlreadySelected) {
      setState(() => _date = null);
      return;
    }

    if (preset != DatePreset.custom) {
      final range = rangeForPreset(preset, DateTime.now());
      setState(() => _date = DateFilter(preset: preset, range: range));
      return;
    }

    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _date?.range,
    );
    if (picked == null || !mounted) return;
    setState(() => _date = DateFilter(preset: DatePreset.custom, range: picked));
  }

  String _presetChipLabel(DatePreset preset) {
    final isPickedCustomRange = preset == DatePreset.custom && _date?.preset == preset;
    if (!isPickedCustomRange) return datePresetLabel(preset, TransactionFilterStrings.of(context));

    final dateOnly = TransactionFilter(date: _date);
    return widget.options.groupLabel(context, dateOnly, FilterGroup.date);
  }

  @override
  Widget build(BuildContext context) {
    final strings = TransactionFilterStrings.of(context);
    final options = widget.options;
    final maxHeight = MediaQuery.of(context).size.height * 0.85;
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;
    final tags = options.tagNamesById.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboardInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  _Section(
                    title: strings.date,
                    children: [
                      for (final preset in DatePreset.values)
                        SureChip(
                          label: _presetChipLabel(preset),
                          selected: _date?.preset == preset,
                          onSelected: (_) => _selectPreset(preset),
                        ),
                    ],
                  ),
                  _Section(
                    title: strings.type,
                    children: [
                      for (final type in TransactionType.values)
                        SureChip(
                          label: typeLabel(type, strings),
                          leading: _TrendDot(trend: _trendOf(type)),
                          selected: _types.contains(type),
                          onSelected: (_) => setState(() => _types = _toggled(_types, type)),
                        ),
                    ],
                  ),
                  if (options.accountNamesById.isNotEmpty)
                    _Section(
                      title: strings.accounts,
                      children: [
                        for (final MapEntry(key: id, value: name) in options.accountNamesById.entries)
                          SureChip(
                            label: name,
                            selected: _accountIds.contains(id),
                            onSelected: (_) => setState(() => _accountIds = _toggled(_accountIds, id)),
                          ),
                      ],
                    ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(strings.categories, style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 8),
                        CategoryFilterTiles(
                          categories: options.categories,
                          selectedIds: _categoryIds,
                          includeSubcategories: _includeSubcategories,
                          onSelectionChanged: (ids) => setState(() => _categoryIds = ids),
                          onIncludeSubcategoriesChanged: (include) =>
                              setState(() => _includeSubcategories = include),
                        ),
                      ],
                    ),
                  ),
                  _Section(
                    title: strings.amount,
                    children: [
                      if (options.amountCeiling > 0) _amountSlider(options.amountCeiling),
                      _AmountField(
                        controller: _minController,
                        label: strings.minAmount,
                        onChanged: (_) => setState(() {}),
                      ),
                      _AmountField(
                        controller: _maxController,
                        label: strings.maxAmount,
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                  ),
                  _Section(
                    title: strings.tags,
                    children: [
                      if (tags.isEmpty) Text(strings.noTagsYet),
                      for (final MapEntry(key: id, value: name) in tags)
                        SureChip(
                          label: name,
                          selected: _tagIds.contains(id),
                          onSelected: (_) => setState(() => _tagIds = _toggled(_tagIds, id)),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(strings.pendingOnly),
                    value: _pendingOnly,
                    onChanged: (value) => setState(() => _pendingOnly = value),
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(TransactionFilter.none),
                        child: Text(strings.reset),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.of(context).pop(_draft()),
                        child: Text(strings.apply),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static MoneyTrend _trendOf(TransactionType type) => switch (type) {
        TransactionType.income => MoneyTrend.inflow,
        TransactionType.expense => MoneyTrend.outflow,
        TransactionType.transfer => MoneyTrend.neutral,
      };

  Widget _amountSlider(double ceiling) {
    final min = (_parseAmount(_minController.text) ?? 0).clamp(0, ceiling).toDouble();
    final max = (_parseAmount(_maxController.text) ?? ceiling).clamp(min, ceiling).toDouble();

    return RangeSlider(
      min: 0,
      max: ceiling,
      values: RangeValues(min, max),
      onChanged: (range) => setState(() {
        _minController.text = range.start > 0 ? _amountText(range.start.roundToDouble()) : '';
        _maxController.text = range.end < ceiling ? _amountText(range.end.roundToDouble()) : '';
      }),
    );
  }

}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: children),
        ],
      ),
    );
  }
}

class _TrendDot extends StatelessWidget {
  final MoneyTrend trend;

  const _TrendDot({required this.trend});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: SureMoney.color(context, trend),
        shape: BoxShape.circle,
      ),
    );
  }
}

class _AmountField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final ValueChanged<String> onChanged;

  const _AmountField({required this.controller, required this.label, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 140,
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
        onChanged: onChanged,
      ),
    );
  }
}

class ActiveFilterBar extends StatelessWidget implements PreferredSizeWidget {
  static const _height = 52.0;

  final TransactionFilter filter;
  final FilterOptions options;
  final ValueChanged<FilterGroup> onClear;

  const ActiveFilterBar({
    super.key,
    required this.filter,
    required this.options,
    required this.onClear,
  });

  @override
  Size get preferredSize => const Size.fromHeight(_height);

  @override
  Widget build(BuildContext context) {
    final strings = TransactionFilterStrings.of(context);
    return SizedBox(
      height: _height,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        children: [
          for (final group in filter.activeGroups)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: InputChip(
                label: Text(
                  options.groupLabel(context, filter, group),
                  semanticsLabel: strings.removeFilter(options.groupLabel(context, filter, group)),
                ),
                onPressed: () => onClear(group),
                onDeleted: () => onClear(group),
              ),
            ),
        ],
      ),
    );
  }
}
