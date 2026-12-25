import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import '../widgets/sure_card.dart';
import '../widgets/sure_chip.dart';
import 'api/fork_api_client.dart';
import 'app_look.dart';
import 'bank_sync_scope.dart';
import 'category_avatar.dart';
import 'device_locale.dart';
import 'minor_units.dart';
import 'spending_comparison.dart';
import 'spending_comparison_period.dart';
import 'strings/server_texts.dart';
import 'strings/spending_comparison_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';
import 'transaction_filter.dart';
import 'transactions_tab_screen.dart';

typedef OpenTransactions = Future<void> Function(BuildContext context, TransactionFilter filter);

Future<void> _pushTransactions(BuildContext context, TransactionFilter filter) => Navigator.push(
      context,
      BankSyncScope.route(context, (_) => TransactionsTabScreen(initialFilter: filter)),
    );

/// Room between the edge of a row's ink and its text.
const _rowInset = SureSpacing.md;

const _cardPadding = EdgeInsets.symmetric(horizontal: SureSpacing.xl - _rowInset, vertical: SureSpacing.xl);

enum _Failure { offline, unauthorized, unsupported, other }

/// The "Spending vs normal" section of the web's reports page. The answer is
/// not kept: the server marks it as not to be stored.
class SpendingComparisonScreen extends StatefulWidget {
  final SpendingComparisonService? service;
  final Future<String?> Function()? accessTokenLoader;
  final DateTime Function() clock;
  final OpenTransactions openTransactions;

  const SpendingComparisonScreen({
    super.key,
    this.service,
    this.accessTokenLoader,
    this.clock = DateTime.now,
    this.openTransactions = _pushTransactions,
  });

  @override
  State<SpendingComparisonScreen> createState() => _SpendingComparisonScreenState();
}

class _SpendingComparisonScreenState extends State<SpendingComparisonScreen> {
  late final _service = widget.service ?? SpendingComparisonService();
  late ComparisonPeriod _period =
      ComparisonPeriod.current(ComparisonSpan.monthly, widget.clock());

  // Null until the period's own answer arrived
  SpendingComparison? _comparison;
  _Failure? _failure;
  int _latestRequest = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _show(ComparisonPeriod period) {
    if (period == _period) return;
    setState(() {
      _period = period;
      _comparison = null;
    });
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final request = ++_latestRequest;
    setState(() => _failure = null);

    SpendingComparison? loaded;
    _Failure? failure;
    try {
      final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
      final token = await loader();
      if (token == null) {
        failure = _Failure.unauthorized;
      } else {
        loaded = await _service.fetch(accessToken: token, period: _period.range);
      }
    } on ForkApiException catch (e) {
      failure = switch (e) {
        _ when e.isNetworkError => _Failure.offline,
        _ when e.isUnauthorized => _Failure.unauthorized,
        _ when e.statusCode == 404 => _Failure.unsupported,
        _ => _Failure.other,
      };
    }
    if (!mounted || request != _latestRequest) return;

    setState(() {
      _comparison = loaded ?? _comparison;
      _failure = failure;
    });
  }

  Future<void> _openTransactions(SpendingCategory category) async {
    final categoryId = category.filterId;
    if (categoryId == null) return;

    final isUncategorized = categoryId == TransactionFilter.uncategorizedId;
    final filter = TransactionFilter(
      date: DateFilter(preset: DatePreset.custom, range: _period.range),
      categoryIds: {categoryId},
      includeSubcategories: !category.isDirect,
      // The web leaves transfers out of Uncategorized, and only there
      types: isUncategorized ? const {TransactionType.expense, TransactionType.income} : const {},
    );
    await widget.openTransactions(context, filter);
    // A transaction may have been changed there
    await _load();
  }

  String _failureText(_Failure failure, SpendingComparisonStrings strings) => switch (failure) {
        _Failure.offline => strings.offline,
        _Failure.unauthorized => strings.signInAgain,
        _Failure.unsupported => strings.unsupportedByServer,
        _Failure.other => strings.loadFailed,
      };

  List<Widget> _content(SpendingComparisonStrings strings) {
    final comparison = _comparison;
    final failure = _failure;
    if (comparison == null) {
      return [
        const SizedBox(height: SureSpacing.huge),
        if (failure == null)
          const Center(child: CircularProgressIndicator())
        else ...[
          Text(_failureText(failure, strings), textAlign: TextAlign.center),
          const SizedBox(height: SureSpacing.xl),
          Center(
            child: OutlinedButton(
              onPressed: _load,
              child: Text(AppLocalizations.of(context).commonTryAgain),
            ),
          ),
        ],
      ];
    }

    return [
      if (failure != null) ...[
        Text(
          strings.outdated,
          style: TextStyle(color: SureColors.of(context).palette.textSecondary),
        ),
        const SizedBox(height: SureSpacing.lg),
      ],
      _Summary(comparison: comparison),
      const SizedBox(height: SureSpacing.xl),
      if (comparison.spent.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: SureSpacing.xxxl),
          child: Text(strings.noSpending, textAlign: TextAlign.center),
        )
      else ...[
        _Changes(comparison: comparison, onOpen: _openTransactions),
        const SizedBox(height: SureSpacing.xl),
        _Spent(
          key: ValueKey(_period),
          comparison: comparison,
          onOpen: _openTransactions,
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final strings = SpendingComparisonStrings.of(context);
    return Scaffold(
      appBar: AppBar(title: SyncStatusTitle(title: strings.title)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(SureSpacing.xl).aboveSystemBar(context),
          children: [
            _PeriodPicker(period: _period, today: widget.clock(), onChanged: _show),
            const SizedBox(height: SureSpacing.lg),
            ..._content(strings),
          ],
        ),
      ),
    );
  }
}

class _PeriodPicker extends StatelessWidget {
  final ComparisonPeriod period;
  final DateTime today;
  final ValueChanged<ComparisonPeriod> onChanged;

  const _PeriodPicker({required this.period, required this.today, required this.onChanged});

  static String _spanLabel(ComparisonSpan span, SpendingComparisonStrings strings) =>
      switch (span) {
        ComparisonSpan.monthly => strings.monthly,
        ComparisonSpan.quarterly => strings.quarterly,
        ComparisonSpan.yearly => strings.yearly,
        ComparisonSpan.last6Months => strings.last6Months,
        ComparisonSpan.last12Months => strings.last12Months,
      };

  String _periodLabel(SpendingComparisonStrings strings) {
    final month = DateFormat.yMMM(deviceLocale);
    return switch (period.span) {
      ComparisonSpan.monthly => DateFormat.yMMMM(deviceLocale).format(period.start),
      ComparisonSpan.quarterly => strings.quarter(period.quarter, period.start.year),
      ComparisonSpan.yearly when period.start.year == today.year =>
        strings.yearToDate(period.start.year),
      ComparisonSpan.yearly => '${period.start.year}',
      ComparisonSpan.last6Months ||
      ComparisonSpan.last12Months =>
        '${month.format(period.start)} – ${month.format(period.end)}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final strings = SpendingComparisonStrings.of(context);
    final previous = period.previous(today);
    final next = period.next(today);

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final span in ComparisonSpan.values)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: SureSpacing.md),
                  child: SureChip(
                    label: _spanLabel(span, strings),
                    selected: span == period.span,
                    onSelected: (_) => onChanged(ComparisonPeriod.current(span, today)),
                  ),
                ),
            ],
          ),
        ),
        Row(
          children: [
            IconButton(
              tooltip: strings.previousPeriod,
              icon: const Icon(Icons.chevron_left),
              onPressed: previous == null ? null : () => onChanged(previous),
            ),
            Expanded(
              child: Text(
                _periodLabel(strings),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: strings.nextPeriod,
              icon: const Icon(Icons.chevron_right),
              onPressed: next == null ? null : () => onChanged(next),
            ),
          ],
        ),
      ],
    );
  }
}

/// Amounts as the web writes them here: whole in the overview, exact beside a
/// category.
class _Amounts {
  static const _webDecimals = 2;

  final String currency;
  final bool hidden;

  const _Amounts(this.currency, {required this.hidden});

  String whole(double amount) => _format(amount, 0);

  String exact(double amount) =>
      _format(amount, min(_webDecimals, storedDecimalsOf(currency)));

  String signed(double change) => '${change < 0 ? '−' : '+'}${whole(change.abs())}';

  String percent(double ratio) =>
      _masked(NumberFormat.percentPattern(deviceLocale).format(ratio.abs()));

  String _format(double amount, int decimals) =>
      _masked(formatMajorUnits(amount, currency, decimals: decimals));

  String _masked(String text) => MoneyMasker.mask(text, hidden: hidden);
}

class _Summary extends StatelessWidget {
  final SpendingComparison comparison;

  const _Summary({required this.comparison});

  @override
  Widget build(BuildContext context) {
    final strings = SpendingComparisonStrings.of(context);
    final amounts = _Amounts(
      comparison.currency,
      hidden: context.watch<PrivacyProvider>().hidden,
    );
    return Text(
      _text(strings, amounts),
      style: TextStyle(color: SureColors.of(context).palette.textSecondary),
    );
  }

  String _text(SpendingComparisonStrings strings, _Amounts amounts) {
    final total = amounts.whole(comparison.total);
    final normal = comparison.normalTotal;
    final baseline = comparison.baseline;
    if (normal == null || baseline == null) return strings.summaryWithoutHistory(total);

    final day = DateFormat.yMMMMd(deviceLocale);
    final summary = comparison.isInProgress ? strings.summarySoFar : strings.summary;
    return summary(
      total: total,
      normal: amounts.whole(normal),
      baselineStart: day.format(baseline.start),
      baselineEnd: day.format(baseline.end),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(_rowInset, 0, _rowInset, SureSpacing.md),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: SureColors.of(context).palette.textSecondary,
            ),
      ),
    );
  }
}

class _Changes extends StatelessWidget {
  final SpendingComparison comparison;
  final ValueChanged<SpendingCategory> onOpen;

  const _Changes({required this.comparison, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final strings = SpendingComparisonStrings.of(context);
    final amounts = _Amounts(
      comparison.currency,
      hidden: context.watch<PrivacyProvider>().hidden,
    );
    final changes = [
      for (final category in comparison.changed)
        (category: category, change: category.notableChange ?? 0),
    ];
    final largest = changes.fold(0.0, (most, row) => max(most, row.change.abs()));

    return SureCard(
      padding: _cardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(strings.whatChanged),
          if (changes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _rowInset),
              child: Text(comparison.isComparable ? strings.noChanges : strings.noHistory),
            ),
          for (final (:category, :change) in changes)
            InkWell(
              onTap: category.filterId == null ? null : () => onOpen(category),
              borderRadius: AppRadii.controlBorder,
              child: Container(
                constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
                padding: const EdgeInsets.symmetric(horizontal: _rowInset, vertical: SureSpacing.sm),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(serverCategoryName(context, category.name), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    const SizedBox(width: SureSpacing.md),
                    Expanded(flex: 3, child: _ChangeBar(share: change / largest)),
                    const SizedBox(width: SureSpacing.md),
                    Text(
                      amounts.signed(change),
                      style: SureMoney.tabular(Theme.of(context).textTheme.bodyMedium),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Grows from the middle, to the left for less and to the right for more.
class _ChangeBar extends StatelessWidget {
  static const _height = 12.0;

  /// From -1 to 1, of the largest change.
  final double share;

  const _ChangeBar({required this.share});

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;

    Widget half({required bool isShown, required AlignmentGeometry from, required Color color}) {
      return Expanded(
        child: isShown
            ? FractionallySizedBox(
                alignment: from,
                widthFactor: share.abs(),
                child: ColoredBox(color: color, child: const SizedBox(height: _height)),
              )
            : const SizedBox(height: _height),
      );
    }

    return Row(
      children: [
        half(
          isShown: share < 0,
          from: AlignmentDirectional.centerEnd,
          color: palette.success,
        ),
        Container(width: 1, height: _height, color: palette.borderPrimary),
        half(
          isShown: share > 0,
          from: AlignmentDirectional.centerStart,
          color: palette.destructive,
        ),
      ],
    );
  }
}

/// The web's treemap as a list, which fits a phone.
class _Spent extends StatefulWidget {
  final SpendingComparison comparison;
  final ValueChanged<SpendingCategory> onOpen;

  const _Spent({super.key, required this.comparison, required this.onOpen});

  @override
  State<_Spent> createState() => _SpentState();
}

class _SpentState extends State<_Spent> {
  Set<String> _expandedNames = const {};

  void _toggle(String name) {
    setState(() {
      _expandedNames = _expandedNames.contains(name)
          ? _expandedNames.difference({name})
          : {..._expandedNames, name};
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = SpendingComparisonStrings.of(context);
    final amounts = _Amounts(
      widget.comparison.currency,
      hidden: context.watch<PrivacyProvider>().hidden,
    );

    final hasExpandable =
        widget.comparison.spent.any((category) => category.spentSubcategories.length > 1);
    // Keeps the amounts in one column beside those rows
    final noButton =
        hasExpandable ? const SizedBox(width: kMinInteractiveDimension) : null;

    List<Widget> rows(SpendingCategory category) {
      final subcategories = category.spentSubcategories;
      final hasSeveral = subcategories.length > 1;
      final isExpanded = hasSeveral && _expandedNames.contains(category.name);
      return [
        _SpentRow(
          category: category,
          name: serverCategoryName(context, category.name),
          amounts: amounts,
          onOpen: widget.onOpen,
          trailing: hasSeveral
              ? IconButton(
                  tooltip: isExpanded ? strings.hideSubcategories : strings.showSubcategories,
                  icon: Icon(isExpanded ? Icons.expand_less : Icons.expand_more),
                  onPressed: () => _toggle(category.name),
                )
              : noButton,
        ),
        if (isExpanded)
          for (final subcategory in subcategories)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: SureSpacing.xxxl),
              child: _SpentRow(
                category: subcategory,
                name: subcategory.isDirect
                    ? strings.withoutSubcategory(serverCategoryName(context, subcategory.name))
                    : serverCategoryName(context, subcategory.name),
                amounts: amounts,
                onOpen: widget.onOpen,
                trailing: noButton,
              ),
            ),
      ];
    }

    return SureCard(
      padding: _cardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(strings.whereItWent),
          for (final category in widget.comparison.spent) ...rows(category),
        ],
      ),
    );
  }
}

class _SpentRow extends StatelessWidget {
  static const _dotSize = 10.0;

  final SpendingCategory category;
  final String name;
  final _Amounts amounts;
  final ValueChanged<SpendingCategory> onOpen;
  final Widget? trailing;

  const _SpentRow({
    required this.category,
    required this.name,
    required this.amounts,
    required this.onOpen,
    this.trailing,
  });

  String? _changeText(SpendingComparisonStrings strings) {
    final change = category.notableChange;
    if (change == null) return null;

    final amount = amounts.exact(change.abs());
    final text = change < 0 ? strings.less(amount) : strings.more(amount);
    final ratio = category.ratio;
    return ratio == null ? text : '$text (${amounts.percent(ratio)})';
  }

  @override
  Widget build(BuildContext context) {
    final strings = SpendingComparisonStrings.of(context);
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;
    final normal = category.normal;
    final changeText = _changeText(strings);
    final changeColor = switch (category.level) {
      SpendingLevel.less => palette.success,
      SpendingLevel.normal => palette.textSecondary,
      SpendingLevel.more => palette.destructive,
    };

    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: category.filterId == null ? null : () => onOpen(category),
            borderRadius: AppRadii.controlBorder,
            child: Container(
              alignment: Alignment.center,
              constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
              padding: const EdgeInsets.symmetric(horizontal: _rowInset, vertical: SureSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: _dotSize,
                    height: _dotSize,
                    margin: const EdgeInsets.only(top: 5),
                    decoration: BoxDecoration(
                      color: parseHexColor(category.color) ?? palette.textSubdued,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: SureSpacing.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name),
                        if (normal != null)
                          Text(
                            strings.normal(amounts.exact(normal)),
                            style: textTheme.bodySmall?.copyWith(color: palette.textSecondary),
                          ),
                        if (changeText != null)
                          Text(
                            changeText,
                            style: textTheme.bodySmall?.copyWith(color: changeColor),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: SureSpacing.md),
                  Text(
                    amounts.exact(category.total),
                    style: SureMoney.tabular(textTheme.titleSmall),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (trailing case final trailing?) trailing,
      ],
    );
  }
}
