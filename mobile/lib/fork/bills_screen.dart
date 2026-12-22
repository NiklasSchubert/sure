import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_tokens.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'api/fork_api_client.dart';
import 'bills_amount.dart';
import 'bills_cache.dart';
import 'bills_occurrence.dart';
import 'bills_occurrence_sheet.dart';
import 'bills_service.dart';
import 'strings/bills_strings.dart';
import 'sync_status.dart';

Future<bool> _openInBrowser(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

class BillsScreen extends StatefulWidget {
  final BillsService? service;
  final BillsCache? cache;
  final Future<String?> Function()? accessTokenLoader;
  final Future<bool> Function(Uri uri) openLink;
  final DateTime Function() clock;

  const BillsScreen({
    super.key,
    this.service,
    this.cache,
    this.accessTokenLoader,
    this.openLink = _openInBrowser,
    this.clock = DateTime.now,
  });

  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  static const _suggestedSnoozeDays = 7;
  static const _maxSnoozeDays = 365;
  static const _messageDuration = Duration(seconds: 4);
  static const _failedUndoDuration = Duration(minutes: 1);

  late final BillsService _service = widget.service ?? BillsService();
  late final BillsCache _cache = widget.cache ?? BillsCache();

  // The screen's own, so an undo cannot outlive the state it needs
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  // Null until a list was loaded, now or earlier
  List<Map<String, dynamic>>? _rawBills;
  BillsUnavailable? _unavailable;
  bool _isLoading = true;
  bool _isOffline = false;
  bool _isBusy = false;

  // Rises whenever the list may have changed, so an older answer can be told
  int _revision = 0;

  // Kept until it succeeds or is refused: only it knows the recorded payment
  VoidCallback? _failedUndo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  Future<void> _initialLoad() async {
    final cached = await _cache.load();
    if (!mounted) return;
    if (cached != null) setState(() => _rawBills = cached);
    await _refresh();
  }

  Future<String?> _accessToken() async {
    final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    final token = await loader();
    if (token == null && mounted) _showError(BillsStrings.of(context).signInAgain);
    return token;
  }

  void _showError(String message) {
    final duration = _failedUndo == null ? _messageDuration : _failedUndoDuration;
    _showMessage(message, onUndo: _failedUndo, duration: duration);
  }

  void _showMessage(String message, {VoidCallback? onUndo, Duration duration = _messageDuration}) {
    final undo = onUndo == null
        ? null
        : SnackBarAction(label: AppLocalizations.of(context).commonUndo, onPressed: onUndo);
    _messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: undo, duration: duration));
  }

  Future<void> _refresh() async {
    if (_rawBills == null) setState(() => _isLoading = true);
    final token = await _accessToken();
    if (token == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    final revision = _revision;
    try {
      final fetched = await _service.fetchAll(accessToken: token);
      if (!mounted) return;
      if (revision != _revision) return await _refresh();

      setState(() {
        _revision++;
        _rawBills = fetched;
        _unavailable = null;
        _isOffline = false;
      });
      await _cache.save(fetched);
    } on ForkApiException catch (e) {
      if (mounted) _showFailure(e, BillsStrings.of(context).loadFailed);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showFailure(ForkApiException error, String fallback) {
    final unavailable = BillsUnavailable.from(error);
    setState(() {
      _isOffline = error.isNetworkError;
      _unavailable = unavailable;
    });
    if (unavailable != null) return;

    final isServerFault = (error.statusCode ?? 0) >= 500;
    final reason = isServerFault ? null : error.message;
    _showError(error.isUnauthorized ? BillsStrings.of(context).signInAgain : reason ?? fallback);
  }

  /// Runs [change] and shows its answer in the list. Returns the answer, or
  /// null after telling the user what went wrong. A change that is itself an
  /// undo passes [retryUndo], which stays on offer while it fails.
  Future<Map<String, dynamic>?> _change(
    Future<Map<String, dynamic>> Function(String token) change, {
    VoidCallback? retryUndo,
  }) async {
    if (_isBusy) return null;
    if (retryUndo != null) _failedUndo = retryUndo;
    _messengerKey.currentState?.removeCurrentSnackBar();
    setState(() => _isBusy = true);
    try {
      final token = await _accessToken();
      if (token == null) return null;

      final changed = await change(token).whenComplete(() => _revision++);
      _failedUndo = null;
      final bills = [
        for (final bill in _rawBills ?? const <Map<String, dynamic>>[])
          bill['id'] == changed['id'] ? changed : bill,
      ];
      if (mounted) {
        setState(() {
          _rawBills = bills;
          _isOffline = false;
        });
      }
      await _cache.save(bills);
      return mounted ? changed : null;
    } on ForkApiException catch (e) {
      if (!mounted) return null;
      final isRefused = !e.isUnauthorized && (e.statusCode ?? 500) < 500;
      if (retryUndo != null && isRefused) _failedUndo = null;
      final isOutdated = const {'record_not_found', 'invalid_state'}.contains(e.errorCode);
      if (isOutdated) {
        _showMessage(BillsStrings.of(context).billChangedElsewhere);
        await _refresh();
      } else {
        _showFailure(e, BillsStrings.of(context).actionFailed);
      }
      return null;
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _openBill(BillOccurrence bill) async {
    final action = await showBillSheet(
      context,
      bill: bill,
      now: widget.clock(),
      changesEnabled: !_isOffline && !_isBusy,
    );
    if (action == null || !mounted) return;

    await switch (action) {
      BillAction.pay => _pay(bill),
      BillAction.markPaid => _markPaid(bill),
      BillAction.skip => _skip(bill),
      BillAction.snooze => _snooze(bill),
      BillAction.changeAmount => _changeAmount(bill),
      BillAction.reopen => _reopen(bill),
    };
  }

  Future<void> _pay(BillOccurrence bill) async {
    final url = bill.paymentUrl;
    if (url == null) return;

    final failed = BillsStrings.of(context).openLinkFailed;
    try {
      final opened = await widget.openLink(url);
      if (!opened) _showMessage(failed);
    } on PlatformException {
      _showMessage(failed);
    }
  }

  Future<void> _markPaid(BillOccurrence bill) async {
    final strings = BillsStrings.of(context);
    final changed = await _change((token) => _service.markPaid(accessToken: token, id: bill.id));
    if (changed == null) return;

    final paymentId = changed['recorded_payment_id']?.toString();
    _showMessage(strings.markedPaid, onUndo: () => _undo(bill, paymentId: paymentId));
  }

  Future<void> _skip(BillOccurrence bill) async {
    final strings = BillsStrings.of(context);
    final changed = await _change((token) => _service.skip(accessToken: token, id: bill.id));
    if (changed != null) _showMessage(strings.billSkipped, onUndo: () => _undo(bill));
  }

  /// Brings back [before], the bill as it was before it was closed.
  Future<void> _undo(BillOccurrence before, {String? paymentId}) async {
    final strings = BillsStrings.of(context);
    final changed = await _change(
      (token) => _service.reopen(
        accessToken: token,
        id: before.id,
        discardPaymentId: paymentId,
        restoreAmount: !before.amountOverridden,
      ),
      retryUndo: () => _undo(before, paymentId: paymentId),
    );
    if (changed != null) _showMessage(strings.reopened);
  }

  Future<void> _reopen(BillOccurrence bill) async {
    final strings = BillsStrings.of(context);
    final changed = await _change((token) => _service.reopen(accessToken: token, id: bill.id));
    if (changed == null) return;

    final reopened = BillOccurrence.tryParse(changed);
    final isStillPaid = reopened != null && reopened.isPartiallyPaid && reopened.remainingCents == 0;
    _showMessage(isStillPaid ? strings.reopenedStillPaid : strings.reopened);
  }

  Future<void> _snooze(BillOccurrence bill) async {
    final strings = BillsStrings.of(context);
    final now = widget.clock();
    final today = DateTime(now.year, now.month, now.day);
    DateTime daysAfter(DateTime day, int days) => DateTime(day.year, day.month, day.day + days);

    final from = bill.effectiveDueOn.isAfter(today) ? bill.effectiveDueOn : today;
    final earliest = daysAfter(bill.dueOn.isAfter(today) ? bill.dueOn : today, 1);
    final until = await showDatePicker(
      context: context,
      initialDate: daysAfter(from, _suggestedSnoozeDays),
      firstDate: earliest,
      lastDate: daysAfter(from, _maxSnoozeDays),
    );
    if (until == null || !mounted) return;

    final changed = await _change(
      (token) => _service.snooze(accessToken: token, id: bill.id, until: until),
    );
    final snoozed = changed == null ? null : BillOccurrence.tryParse(changed);
    if (snoozed != null) _showMessage(billDueLabel(snoozed, strings, now));
  }

  Future<void> _changeAmount(BillOccurrence bill) async {
    final strings = BillsStrings.of(context);
    final hideAmounts = context.read<PrivacyProvider>().hidden;
    final amount = await showBillAmountSheet(
      context,
      currency: bill.currency,
      centsPerUnit: bill.centsPerUnit,
      initialCents: hideAmounts ? null : bill.expectedCents,
    );
    if (amount == null || !mounted) return;

    final changed = await _change(
      (token) => _service.changeAmount(accessToken: token, id: bill.id, amount: amount),
    );
    if (changed != null) _showMessage(strings.amountChanged);
  }

  Widget _body(BillsStrings strings) {
    final unavailable = _unavailable;
    if (unavailable != null) {
      return _Notice(
        text: switch (unavailable) {
          BillsUnavailable.previewFeaturesOff => strings.previewFeaturesOff,
          BillsUnavailable.recurringOff => strings.recurringOff,
          BillsUnavailable.unsupportedByServer => strings.unsupportedByServer,
        },
        onTryAgain: _refresh,
      );
    }

    final rawBills = _rawBills;
    if (rawBills == null) {
      if (_isLoading) return const Center(child: CircularProgressIndicator());
      return _Notice(
        text: _isOffline ? strings.offlineWithoutList : strings.loadFailed,
        onTryAgain: _refresh,
      );
    }

    final now = widget.clock();
    final bills = rawBills.map(BillOccurrence.tryParse).whereType<BillOccurrence>();
    final overview = BillsOverview.from(bills, now);
    List<Widget> rows(List<BillOccurrence> section) => [
          for (final bill in section)
            _BillRow(key: ValueKey(bill.id), bill: bill, now: now, onTap: () => _openBill(bill)),
        ];

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (_isOffline) const _OfflineHint(),
          if (overview.isEmpty)
            const _NoBills()
          else
            _LeftHeader(leftByCurrency: overview.leftThisMonthByCurrency),
          _Section(title: strings.overdue, rows: rows(overview.overdue)),
          _Section(title: strings.thisMonth, rows: rows(overview.thisMonth)),
          _Section(title: strings.later, rows: rows(overview.later)),
          _Section(title: strings.paidThisMonth, rows: rows(overview.paidThisMonth)),
          if (overview.skippedThisMonth.isNotEmpty)
            ExpansionTile(
              title: Text(strings.skippedBills(overview.skippedThisMonth.length)),
              children: rows(overview.skippedThisMonth),
            ),
          if (overview.paused.isNotEmpty)
            ExpansionTile(
              title: Text(strings.pausedBills(overview.paused.length)),
              children: rows(overview.paused),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        appBar: AppBar(title: SyncStatusTitle(title: strings.title)),
        body: _body(strings),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  final String text;
  final VoidCallback onTryAgain;

  const _Notice({required this.text, required this.onTryAgain});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: onTryAgain,
              child: Text(AppLocalizations.of(context).commonTryAgain),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoBills extends StatelessWidget {
  const _NoBills();

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          Text(strings.noBills, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            strings.noBillsDescription,
            textAlign: TextAlign.center,
            style: TextStyle(color: SureColors.of(context).palette.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _OfflineHint extends StatelessWidget {
  const _OfflineHint();

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    return Container(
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
              BillsStrings.of(context).offline,
              style: TextStyle(color: palette.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _LeftHeader extends StatelessWidget {
  final Map<String, BillTotal> leftByCurrency;

  const _LeftHeader({required this.leftByCurrency});

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;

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
            strings.leftThisMonth,
            style: textTheme.labelMedium?.copyWith(color: palette.textSecondary),
          ),
          const SizedBox(height: 4),
          if (leftByCurrency.isEmpty) Text(strings.nothingLeft, style: textTheme.titleLarge),
          for (final MapEntry(key: currency, value: left) in leftByCurrency.entries)
            Text(
              MoneyMasker.mask(
                formatBillAmount(left.cents, currency, centsPerUnit: left.centsPerUnit),
                hidden: hideAmounts,
              ),
              style: SureMoney.tabular(textTheme.titleLarge),
            ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> rows;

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

class _BillRow extends StatelessWidget {
  final BillOccurrence bill;
  final DateTime now;
  final VoidCallback onTap;

  const _BillRow({super.key, required this.bill, required this.now, required this.onTap});

  int get _shownCents => switch (bill.state) {
        BillState.paid => bill.paidCents,
        BillState.skipped || BillState.missed => bill.expectedCents,
        _ => bill.remainingCents,
      };

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final palette = SureColors.of(context).palette;
    final isOverdue = bill.state == BillState.overdue;

    String amount(int cents) => MoneyMasker.mask(
          formatBillAmount(cents, bill.currency, centsPerUnit: bill.centsPerUnit),
          hidden: hideAmounts,
        );
    final subtitle = [
      billDueLabel(bill, strings, now),
      if (bill.isPartiallyPaid) strings.paidOf(amount(bill.paidCents), amount(bill.expectedCents)),
    ].join(' · ');

    return ListTile(
      onTap: onTap,
      title: Text(bill.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Row(
        children: [
          Flexible(
            child: Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: isOverdue ? palette.destructive : palette.textSecondary),
            ),
          ),
          if (bill.autopay) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: strings.autopay,
              child: Icon(Icons.autorenew, size: 14, color: palette.textSecondary),
            ),
          ],
        ],
      ),
      trailing: Text(
        amount(_shownCents),
        style: SureMoney.tabular(Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}
