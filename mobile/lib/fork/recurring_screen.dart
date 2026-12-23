import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_tokens.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'busy.dart';
import 'device_locale.dart';
import 'minor_units.dart';
import 'recurring_cache.dart';
import 'recurring_form_screen.dart';
import 'recurring_series.dart';
import 'recurring_service.dart';
import 'strings/recurring_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';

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

  // Null until a list was loaded, now or earlier
  List<Map<String, dynamic>>? _rawSeries;

  // Counts loads and local changes, so that a load older than what is shown
  // can be told apart
  int _step = 0;
  int _shownStep = 0;
  Future<void> _cacheWrites = Future.value();
  bool _isLoading = true;
  bool _isOffline = false;
  bool _isBusy = false;
  String? _changingId;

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
    if (token == null && mounted) _showMessage(RecurringStrings.of(context).signInAgain);
    return token;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _showFailure(ForkApiException error, String fallback) {
    _showMessage(error.isUnauthorized ? RecurringStrings.of(context).signInAgain : fallback);
  }

  Future<void> _refresh() async {
    final token = await _accessToken();
    if (token == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    try {
      await _load(token);
      if (mounted) setState(() => _isOffline = false);
    } on ForkApiException catch (e) {
      if (!mounted) return;
      setState(() => _isOffline = e.isNetworkError);
      if (!e.isNetworkError) _showFailure(e, RecurringStrings.of(context).loadFailed);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _load(String token) async {
    while (mounted) {
      final startedAt = ++_step;
      final fetched = await _service.fetchAll(accessToken: token);
      if (!mounted) return;

      final isOutdated = startedAt < _shownStep;
      if (isOutdated) continue;
      return _show(fetched, step: startedAt);
    }
  }

  Future<void> _replaceSeries(
    List<Map<String, dynamic>> Function(List<Map<String, dynamic>>) change,
  ) {
    return _show(change(_rawSeries ?? const []), step: ++_step);
  }

  Future<void> _show(List<Map<String, dynamic>> series, {required int step}) {
    _rawSeries = series;
    _shownStep = step;
    if (mounted) setState(() {});
    return _cacheWrites = _cacheWrites.then((_) => _cache.save(series));
  }

  Future<void> _changeSeries(
    RecurringSeries series,
    Future<void> Function(String token) action,
  ) async {
    if (_isBusy || !mounted) return;

    final strings = RecurringStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _isBusy = true;
      _changingId = series.id;
    });
    try {
      final token = await _accessToken();
      if (token == null) return;
      await action(token);
    } on ForkApiException catch (e) {
      final reason = switch (e) {
        _ when e.isUnsentWrite => strings.neverSent,
        _ when e.isUnauthorized => strings.signInAgain,
        _ => strings.actionFailed,
      };
      messenger.showSnackBar(SnackBar(content: Text(reason)));
      // The change may have been made although its answer got lost
      if (mounted && !e.isUnauthorized && !e.wasNeverSent) await _refresh();
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _changingId = null;
        });
      }
    }
  }

  Future<void> _setStatus(RecurringSeries series, String status) {
    return _changeSeries(series, (token) async {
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

  Future<void> _create({required bool isIncome}) {
    return _openForm(
      (onMaybeSaved) => RecurringFormScreen.create(
        isIncome: isIncome,
        onSaved: _showSaved,
        onMaybeSaved: onMaybeSaved,
        service: _service,
        accessTokenLoader: widget.accessTokenLoader,
        clock: widget.clock,
      ),
    );
  }

  Future<void> _edit(RecurringSeries series) {
    return _openForm(
      (onMaybeSaved) => RecurringFormScreen.edit(
        seriesId: series.id,
        isIncome: series.isIncome,
        onSaved: _showSaved,
        onMaybeSaved: onMaybeSaved,
        service: _service,
        accessTokenLoader: widget.accessTokenLoader,
        clock: widget.clock,
      ),
    );
  }

  Future<void> _openForm(RecurringFormScreen Function(VoidCallback onMaybeSaved) buildForm) async {
    final isAlreadyLeaving = ModalRoute.of(context)?.isCurrent == false;
    if (isAlreadyLeaving) return;

    var mayHaveUnseenChanges = false;
    final form = buildForm(() => mayHaveUnseenChanges = true);
    await Navigator.push(context, BankSyncScope.route<void>(context, (_) => form));
    if (mayHaveUnseenChanges && mounted) await _refresh();
  }

  void _showSaved(Map<String, dynamic> saved) {
    _replaceSeries(
      (all) => [
        for (final s in all)
          if (s['id'] != saved['id']) s,
        saved,
      ],
    );
  }

  Future<void> _delete(RecurringSeries series) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(RecurringStrings.of(context).deleteQuestion(series.displayName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: Text(AppLocalizations.of(context).commonDelete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _changeSeries(series, (token) async {
      await _service.delete(accessToken: token, id: series.id);
      await _replaceSeries(
        (all) => all.where((s) => s['id'] != series.id).toList(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = RecurringStrings.of(context);
    final rawSeries = _rawSeries;
    final series = [...?rawSeries?.map(RecurringSeries.fromJson)];
    final overview = RecurringOverview.from(series, widget.clock());
    final hasList = rawSeries != null;
    final actionsEnabled = hasList && !_isOffline && !_isBusy;
    final hasActive = overview.overdue.isNotEmpty ||
        overview.nextSevenDays.isNotEmpty ||
        overview.later.isNotEmpty;

    _SeriesRow row(RecurringSeries s) => _SeriesRow(
          series: s,
          actionsEnabled: actionsEnabled,
          isChanging: _changingId == s.id,
          onEdit: () => _edit(s),
          onPauseOrResume: () => _setStatus(s, s.isActive ? 'inactive' : 'active'),
          onDelete: () => _delete(s),
        );

    return Scaffold(
      appBar: AppBar(
        title: SyncStatusTitle(title: strings.title),
        actions: [
          PopupMenuButton<bool>(
            icon: const Icon(Icons.add),
            tooltip: strings.add,
            enabled: actionsEnabled,
            onSelected: (isIncome) => _create(isIncome: isIncome),
            itemBuilder: (_) => [
              PopupMenuItem(value: false, child: Text(strings.newBill)),
              PopupMenuItem(value: true, child: Text(strings.newIncome)),
            ],
          ),
        ],
      ),
      body: hasList ? _list(strings, overview, row, hasActive: hasActive) : _unloaded(strings),
    );
  }

  Widget _unloaded(RecurringStrings strings) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    return LoadFailedView(
      message: _isOffline ? strings.offlineWithoutList : strings.loadFailed,
      onRetry: _refresh,
    );
  }

  Widget _list(
    RecurringStrings strings,
    RecurringOverview overview,
    Widget Function(RecurringSeries series) row, {
    required bool hasActive,
  }) {
    return Column(
      children: [
        if (_isBusy || _isLoading) const LinearProgressIndicator(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 32).aboveSystemBar(context),
              children: [
                if (_isOffline) const _OfflineHint(),
                _DueHeader(centsByCurrency: overview.dueNext30DaysCentsByCurrency),
                if (!hasActive)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(child: Text(strings.noRecurring)),
                  ),
                _Section(title: strings.overdue, rows: overview.overdue.map(row)),
                _Section(title: strings.nextSevenDays, rows: overview.nextSevenDays.map(row)),
                _Section(title: strings.later, rows: overview.later.map(row)),
                if (overview.dormant.isNotEmpty)
                  ExpansionTile(
                    title: Text(strings.pausedSeries(overview.dormant.length)),
                    children: overview.dormant.map(row).toList(),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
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
              RecurringStrings.of(context).offline,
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
    final strings = RecurringStrings.of(context);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;

    final totals = [
      for (final MapEntry(key: currency, value: cents) in centsByCurrency.entries)
        MoneyMasker.mask(formatMinorUnits(cents, currency), hidden: hideAmounts),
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
            strings.dueNext30Days,
            style: textTheme.labelMedium?.copyWith(color: palette.textSecondary),
          ),
          const SizedBox(height: 4),
          if (totals.isEmpty)
            Text(strings.nothingDue, style: textTheme.titleLarge)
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

enum _RowAction { edit, pauseOrResume, delete }

class _SeriesRow extends StatelessWidget {
  final RecurringSeries series;
  final bool actionsEnabled;
  final bool isChanging;
  final VoidCallback onEdit;
  final VoidCallback onPauseOrResume;
  final VoidCallback onDelete;

  const _SeriesRow({
    required this.series,
    required this.actionsEnabled,
    required this.isChanging,
    required this.onEdit,
    required this.onPauseOrResume,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final strings = RecurringStrings.of(context);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;
    final nextDate = series.nextExpectedDate;
    final nextDateText =
        nextDate == null ? strings.noNextDate : DateFormat.MMMEd(deviceLocale).format(nextDate);
    final subtitle = [nextDateText, series.accountName].whereType<String>().join(' · ');

    final schedule = series.schedule;
    final subtitleStyle = TextStyle(color: palette.textSecondary);

    final cents = series.amountCents;
    // Display convention of the transaction list: money in positive, money out negative
    final amountText = cents == null
        ? series.amountText
        : formatMinorUnits(-cents, series.currency);
    final trend = series.isIncome ? MoneyTrend.inflow : MoneyTrend.outflow;

    return ListTile(
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      title: Text(series.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: actionsEnabled ? onEdit : null,
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: subtitleStyle,
                ),
              ),
              if (series.autopay) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: strings.autopay,
                  child: Icon(Icons.autorenew, size: 14, color: palette.textSecondary),
                ),
              ],
            ],
          ),
          if (schedule != null)
            Text(
              strings.scheduleText(schedule),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: subtitleStyle,
            ),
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
            icon: isChanging ? const BusySpinner() : null,
            onSelected: (action) => switch (action) {
              _RowAction.edit => onEdit(),
              _RowAction.pauseOrResume => onPauseOrResume(),
              _RowAction.delete => onDelete(),
            },
            itemBuilder: (context) => [
              PopupMenuItem(value: _RowAction.edit, child: Text(strings.edit)),
              PopupMenuItem(
                value: _RowAction.pauseOrResume,
                child: Text(series.isActive ? strings.pause : strings.resume),
              ),
              PopupMenuItem(
                value: _RowAction.delete,
                child: Text(AppLocalizations.of(context).commonDelete),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
