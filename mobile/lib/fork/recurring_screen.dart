import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_tokens.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'fork_strings.dart';
import 'sync_status.dart';
import 'recurring_cache.dart';
import 'recurring_series.dart';
import 'recurring_service.dart';

class RecurringScreen extends StatefulWidget {
  final RecurringService? service;
  final RecurringCache? cache;
  final Future<String?> Function()? accessTokenLoader;
  final DateTime Function() clock;

  const RecurringScreen({
    super.key,
    this.service,
    this.cache,
    this.accessTokenLoader,
    this.clock = DateTime.now,
  });

  @override
  State<RecurringScreen> createState() => _RecurringScreenState();
}

class _RecurringScreenState extends State<RecurringScreen> {
  late final RecurringService _service = widget.service ?? RecurringService();
  late final RecurringCache _cache = widget.cache ?? RecurringCache();

  List<Map<String, dynamic>> _rawSeries = const [];
  bool _isLoading = true;
  bool _isOffline = false;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  Future<void> _initialLoad() async {
    final cached = await _cache.load();
    if (!mounted) return;
    if (cached != null) setState(() => _rawSeries = cached);
    await _refresh();
  }

  Future<String?> _accessToken() async {
    final loader =
        widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    final token = await loader();
    if (token == null) _showMessage(ForkStrings.signInAgain);
    return token;
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _showFailure(RecurringApiException error, String fallback) {
    _showMessage(error.isUnauthorized ? ForkStrings.signInAgain : fallback);
  }

  Future<void> _refresh() async {
    final token = await _accessToken();
    if (token == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    try {
      final fetched = await _service.fetchAll(accessToken: token);
      await _cache.save(fetched);
      if (!mounted) return;
      setState(() {
        _rawSeries = fetched;
        _isOffline = false;
      });
    } on RecurringApiException catch (e) {
      if (!mounted) return;
      setState(() => _isOffline = e.isNetworkError);
      if (!e.isNetworkError) _showFailure(e, ForkStrings.recurringLoadFailed);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _replaceSeries(
    List<Map<String, dynamic>> Function(List<Map<String, dynamic>>) change,
  ) async {
    final next = change(_rawSeries);
    await _cache.save(next);
    if (!mounted) return;
    setState(() => _rawSeries = next);
  }

  Future<void> _runAction(Future<void> Function(String token) action) async {
    final token = await _accessToken();
    if (token == null) return;

    setState(() => _isBusy = true);
    try {
      await action(token);
    } on RecurringApiException catch (e) {
      if (mounted) setState(() => _isOffline = e.isNetworkError);
      _showFailure(e, ForkStrings.recurringActionFailed);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _setStatus(RecurringSeries series, String status) {
    return _runAction((token) async {
      final updated = await _service.setStatus(
        accessToken: token,
        id: series.id,
        status: status,
      );
      await _replaceSeries(
        (all) => [for (final s in all) s['id'] == series.id ? updated : s],
      );
    });
  }

  Future<void> _delete(RecurringSeries series) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(ForkStrings.deleteRecurringQuestion(series.displayName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(ForkStrings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(ForkStrings.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _runAction((token) async {
      await _service.delete(accessToken: token, id: series.id);
      await _replaceSeries(
        (all) => all.where((s) => s['id'] != series.id).toList(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final series = _rawSeries.map(RecurringSeries.fromJson).toList();
    final overview = RecurringOverview.from(series, widget.clock());
    final actionsEnabled = !_isOffline && !_isBusy;
    final hasActive = overview.overdue.isNotEmpty ||
        overview.nextSevenDays.isNotEmpty ||
        overview.later.isNotEmpty;

    _SeriesRow row(RecurringSeries s) => _SeriesRow(
          series: s,
          actionsEnabled: actionsEnabled,
          onPauseOrResume: () => _setStatus(s, s.isActive ? 'inactive' : 'active'),
          onDelete: () => _delete(s),
        );

    final showsSpinner = _isLoading && _rawSeries.isEmpty;

    return Scaffold(
      appBar: AppBar(title: const SyncStatusTitle(title: ForkStrings.recurring)),
      body: showsSpinner
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  if (_isOffline) const _OfflineHint(),
                  _DueHeader(centsByCurrency: overview.dueNext30DaysCentsByCurrency),
                  if (!hasActive)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: Text(ForkStrings.noRecurring)),
                    ),
                  _Section(title: ForkStrings.overdue, rows: overview.overdue.map(row)),
                  _Section(title: ForkStrings.nextSevenDays, rows: overview.nextSevenDays.map(row)),
                  _Section(title: ForkStrings.later, rows: overview.later.map(row)),
                  if (overview.dormant.isNotEmpty)
                    ExpansionTile(
                      title: Text('${ForkStrings.pausedSeries} (${overview.dormant.length})'),
                      children: overview.dormant.map(row).toList(),
                    ),
                ],
              ),
            ),
    );
  }
}

String _formatCents(BuildContext context, int cents, String currency) {
  final locale = Localizations.localeOf(context).toString();
  final formatter = NumberFormat.simpleCurrency(locale: locale, name: currency);
  final minorUnits = pow(10, formatter.decimalDigits ?? 2);
  return formatter.format(cents / minorUnits);
}

class _OfflineHint extends StatelessWidget {
  const _OfflineHint();

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.surfaceInset,
        borderRadius: BorderRadius.circular(SureTokens.radiusMd),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off, size: 18, color: palette.textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              ForkStrings.recurringOffline,
              style: TextStyle(color: palette.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _DueHeader extends StatelessWidget {
  final Map<String, int> centsByCurrency;

  const _DueHeader({required this.centsByCurrency});

  @override
  Widget build(BuildContext context) {
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;

    final totals = [
      for (final MapEntry(key: currency, value: cents) in centsByCurrency.entries)
        MoneyMasker.mask(_formatCents(context, cents, currency), hidden: hideAmounts),
    ];

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(SureTokens.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ForkStrings.dueNext30Days,
            style: textTheme.labelMedium?.copyWith(color: palette.textSecondary),
          ),
          const SizedBox(height: 4),
          if (totals.isEmpty)
            Text(ForkStrings.nothingDue, style: textTheme.titleLarge)
          else
            for (final total in totals)
              Text(total, style: SureMoney.tabular(textTheme.titleLarge)),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final Iterable<Widget> rows;

  const _Section({required this.title, required this.rows});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();

    final palette = SureColors.of(context).palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            title,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: palette.textSubdued),
          ),
        ),
        ...rows,
      ],
    );
  }
}

enum _RowAction { pauseOrResume, delete }

class _SeriesRow extends StatelessWidget {
  final RecurringSeries series;
  final bool actionsEnabled;
  final VoidCallback onPauseOrResume;
  final VoidCallback onDelete;

  const _SeriesRow({
    required this.series,
    required this.actionsEnabled,
    required this.onPauseOrResume,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();

    final nextDate = series.nextExpectedDate;
    final nextDateText =
        nextDate == null ? ForkStrings.noNextDate : DateFormat.MMMEd(locale).format(nextDate);
    final subtitle = [nextDateText, series.accountName].whereType<String>().join(' · ');

    final cents = series.amountCents;
    // Display convention of the transaction list: money in positive, money out negative
    final amountText = cents == null
        ? series.amountText
        : _formatCents(context, -cents, series.currency);
    final trend = series.isIncome ? MoneyTrend.inflow : MoneyTrend.outflow;

    return ListTile(
      title: Text(series.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Row(
        children: [
          Flexible(
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.textSecondary),
            ),
          ),
          if (series.autopay) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: ForkStrings.autopay,
              child: Icon(Icons.autorenew, size: 14, color: palette.textSecondary),
            ),
          ],
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MoneyText(
            MoneyMasker.mask(amountText, hidden: hideAmounts),
            trend: trend,
            style: textTheme.titleMedium,
          ),
          PopupMenuButton<_RowAction>(
            enabled: actionsEnabled,
            onSelected: (action) => switch (action) {
              _RowAction.pauseOrResume => onPauseOrResume(),
              _RowAction.delete => onDelete(),
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: _RowAction.pauseOrResume,
                child: Text(series.isActive ? ForkStrings.pause : ForkStrings.resume),
              ),
              const PopupMenuItem(
                value: _RowAction.delete,
                child: Text(ForkStrings.delete),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
