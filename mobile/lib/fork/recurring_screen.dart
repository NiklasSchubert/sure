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
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'busy.dart';
import 'collapsing_page.dart';
import 'device_locale.dart';
import 'list_page_parts.dart';
import 'minor_units.dart';
import 'recurring_cache.dart';
import 'recurring_form_screen.dart';
import 'recurring_series.dart';
import 'recurring_service.dart';
import 'snack_bars.dart';
import 'strings/recurring_strings.dart';

enum _DetectionAction { detect, cleanUp, switchOff, switchOn }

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

  /// Whether the family uses recurring transactions. Null until the server has
  /// told.
  bool? _isEnabled;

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
    if (token == null && mounted) _showError(RecurringStrings.of(context).signInAgain);
    return token;
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showError(message);
  }

  void _showFailure(ForkApiException error, String fallback) {
    _showError(error.isUnauthorized ? RecurringStrings.of(context).signInAgain : fallback);
  }

  Future<void> _refresh() async {
    final token = await _accessToken();
    if (token == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    try {
      await Future.wait([_load(token), _loadIsEnabled(token)]);
      if (mounted) setState(() => _isOffline = false);
    } on ForkApiException catch (e) {
      if (!mounted) return;
      setState(() => _isOffline = e.isNetworkError);
      if (!e.isNetworkError) _showFailure(e, RecurringStrings.of(context).loadFailed);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadIsEnabled(String token) async {
    final isEnabled = await _service.fetchIsEnabled(accessToken: token);
    if (isEnabled != null && mounted) setState(() => _isEnabled = isEnabled);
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

  Future<void> _runDetectionAction(_DetectionAction action) async {
    if (_isBusy) return;
    final strings = RecurringStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isBusy = true);
    try {
      final token = await _accessToken();
      if (token == null) return;
      final doneMessage = await _sendDetectionAction(action, token, strings);
      await _refresh();
      if (doneMessage == null) return;

      final hasSuggestions = _rawSeries?.any((series) => series['status'] == 'suggested') ?? false;
      final isAboutSuggestions = action == _DetectionAction.detect && hasSuggestions;
      final message = [doneMessage, if (isAboutSuggestions) strings.suggestionsInBills].join('. ');
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } on ForkApiException catch (e) {
      messenger.showError(strings.detectionFailure(e));
      if (e.mayHaveSucceeded) await _refresh();
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Completes with what to tell the user, null when the page shows it.
  Future<String?> _sendDetectionAction(
    _DetectionAction action,
    String token,
    RecurringStrings strings,
  ) async {
    switch (action) {
      case _DetectionAction.detect:
        return strings.detectedPatterns(await _service.detectPatterns(accessToken: token));
      case _DetectionAction.cleanUp:
        return strings.cleanedUp(await _service.cleanUp(accessToken: token));
      case _DetectionAction.switchOff:
        await _service.setEnabled(false, accessToken: token);
        return null;
      case _DetectionAction.switchOn:
        await _service.setEnabled(true, accessToken: token);
        return null;
    }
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
      messenger.showError(reason);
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
    final isEnabled = _isEnabled;
    final isSwitchedOff = isEnabled == false;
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

    return CollapsingPage(
      title: strings.title,
      actions: [
        PopupMenuButton<bool>(
          icon: const Icon(Icons.add),
          tooltip: strings.add,
          enabled: actionsEnabled && !isSwitchedOff,
          onSelected: (isIncome) => _create(isIncome: isIncome),
          itemBuilder: (_) => [
            PopupMenuItem(value: false, child: Text(strings.newBill)),
            PopupMenuItem(value: true, child: Text(strings.newIncome)),
          ],
        ),
        if (isEnabled != null)
          PopupMenuButton<_DetectionAction>(
            tooltip: strings.moreActions,
            enabled: actionsEnabled,
            onSelected: _runDetectionAction,
            itemBuilder: (_) => [
              for (final (action, label) in _detectionActions(strings, isEnabled: isEnabled))
                PopupMenuItem(value: action, child: Text(label)),
            ],
          ),
      ],
      belowHeader: hasList && (_isBusy || _isLoading) ? const LinearProgressIndicator() : null,
      onRefresh: hasList ? _refresh : null,
      slivers: hasList
          ? _buildList(strings, overview, row, hasActive: hasActive)
          : [PageFill(child: _buildMissing(strings))],
    );
  }

  List<(_DetectionAction, String)> _detectionActions(
    RecurringStrings strings, {
    required bool isEnabled,
  }) {
    if (!isEnabled) return [(_DetectionAction.switchOn, strings.switchOn)];
    return [
      (_DetectionAction.detect, strings.detectPatterns),
      (_DetectionAction.cleanUp, strings.cleanUp),
      (_DetectionAction.switchOff, strings.switchOff),
    ];
  }

  Widget _buildMissing(RecurringStrings strings) {
    if (_isLoading) return const CircularProgressIndicator();
    return PageMessage.failed(
      isOffline: _isOffline,
      message: _isOffline ? strings.offlineWithoutList : strings.loadFailed,
      onRetry: _refresh,
    );
  }

  List<Widget> _buildList(
    RecurringStrings strings,
    RecurringOverview overview,
    Widget Function(RecurringSeries series) row, {
    required bool hasActive,
  }) {
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    return [
      PageList(
        children: [
          if (_isOffline) PageNotice(icon: Icons.cloud_off, text: strings.offline),
          if (_isEnabled == false)
            PageNotice(icon: Icons.pause_circle_outline, text: strings.switchedOff),
          TotalsCard(
            label: strings.dueNext30Days,
            totals: [
              for (final MapEntry(key: currency, value: cents)
                  in overview.dueNext30DaysCentsByCurrency.entries)
                MoneyMasker.mask(formatMinorUnits(cents, currency), hidden: hideAmounts),
            ],
            emptyText: strings.nothingDue,
          ),
          if (!hasActive) PageMessage(icon: Icons.event_repeat, title: strings.noRecurring),
        ],
      ),
      RowSection(title: strings.overdue, rows: overview.overdue.map(row).toList()),
      RowSection(title: strings.nextSevenDays, rows: overview.nextSevenDays.map(row).toList()),
      RowSection(title: strings.later, rows: overview.later.map(row).toList()),
      PageList(
        padding: const EdgeInsets.only(bottom: SureSpacing.huge),
        children: [
          if (overview.dormant.isNotEmpty)
            ExpandableRows(
              title: strings.pausedSeries(overview.dormant.length),
              rows: overview.dormant.map(row).toList(),
            ),
        ],
      ),
    ];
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

    return AmountPlacement(
      name: Text(series.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
      amount: MoneyMasker.mask(amountText, hidden: hideAmounts),
      amountStyle: SureMoney.style(context, trend: trend, base: textTheme.titleMedium),
      controlsWidth: kMinInteractiveDimension,
      builder: (_, title, amount) => ListTile(
        contentPadding: const EdgeInsets.only(left: SureSpacing.xl, right: SureSpacing.xs),
        title: title,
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
            if (amount != null) amount,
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
      ),
    );
  }
}
