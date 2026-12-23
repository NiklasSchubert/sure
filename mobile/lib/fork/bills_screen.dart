import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
import 'bills_payment.dart';
import 'bills_payment_picker.dart';
import 'bills_payment_publisher.dart';
import 'bills_payment_sheet.dart';
import 'bills_review.dart';
import 'bills_service.dart';
import 'bills_suggestion.dart';
import 'busy.dart';
import 'minor_units.dart';
import 'open_link.dart';
import 'strings/bills_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';

enum _Reload { failed, withoutSuggestions, complete }

class BillsScreen extends StatefulWidget {
  final BillsService? service;
  final BillsCache? cache;
  final Future<String?> Function()? accessTokenLoader;
  final Future<bool> Function(Uri uri) openLink;
  final DateTime Function() clock;
  final PublishLinkedPayment? publishLinkedPayment;

  const BillsScreen({
    super.key,
    this.service,
    this.cache,
    this.accessTokenLoader,
    this.openLink = openLinkOutside,
    this.clock = DateTime.now,
    this.publishLinkedPayment,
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

  // Kept, so a payment is still published when the user leaves meanwhile
  late final PublishLinkedPayment _publishLinkedPayment;

  // The screen's own, so an undo cannot outlive the state it needs
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  // Tells a user who left meanwhile what became of a change
  late ScaffoldMessengerState _outerMessenger;

  // Null until a list was loaded, now or earlier
  List<Map<String, dynamic>>? _rawBills;
  List<BillSuggestion> _suggestions = const [];
  BillsUnavailable? _unavailable;
  bool _isLoading = true;
  bool _isOffline = false;
  bool _isBusy = false;

  /// What on the page is being decided, null for a change made elsewhere.
  BillDecision? _deciding;

  // Only a load makes it true. A list from the cache or from before a change
  // with an unknown outcome is not fit to base another change on.
  bool _isUpToDate = false;

  // Rises whenever the list may have changed, so an older answer can be told
  int _revision = 0;

  // Kept until it succeeds or is refused: only it knows the recorded payment
  VoidCallback? _failedUndo;

  @override
  void initState() {
    super.initState();
    _publishLinkedPayment = widget.publishLinkedPayment ?? LinkedPaymentPublisher.of(context).publish;
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _outerMessenger = ScaffoldMessenger.of(context);
  }

  Future<void> _initialLoad() async {
    final cached = await _cache.load();
    if (!mounted) return;
    if (cached != null) setState(() => _rawBills = cached);
    await _refresh();
  }

  Future<String?> _accessToken({ValueChanged<String>? onRefused}) async {
    final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    final token = await loader();
    if (token == null && mounted) (onRefused ?? _showError)(BillsStrings.of(context).signInAgain);
    return token;
  }

  void _showError(String message) {
    final failedUndo = _failedUndo;
    _showMessage(
      message,
      action: failedUndo == null ? null : _undoAction(failedUndo),
      duration: failedUndo == null ? _messageDuration : _failedUndoDuration,
    );
  }

  SnackBarAction _undoAction(VoidCallback onUndo) =>
      SnackBarAction(label: AppLocalizations.of(context).commonUndo, onPressed: onUndo);

  void _showMessage(String message, {SnackBarAction? action, Duration duration = _messageDuration}) {
    _messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action, duration: duration));
  }

  /// Loads everything again, with [token] when one is at hand. A failure is
  /// told unless [isSilent].
  Future<_Reload> _refresh({String? token, bool isSilent = false}) async {
    if (!mounted) return _Reload.failed;
    if (_rawBills == null) setState(() => _isLoading = true);
    final accessToken = token ?? await _accessToken();
    if (accessToken == null) {
      if (mounted) setState(() => _isLoading = false);
      return _Reload.failed;
    }

    final revision = _revision;
    try {
      final suggestionsLoad = _loadSuggestions(accessToken);
      final fetched = await _service.fetchAll(accessToken: accessToken);
      final suggestions = await suggestionsLoad;
      if (!mounted) return _Reload.failed;
      if (revision != _revision) return await _refresh(token: accessToken, isSilent: isSilent);

      setState(() {
        _revision++;
        _rawBills = fetched;
        _suggestions = suggestions ?? _suggestions;
        _unavailable = null;
        _isOffline = false;
        _isUpToDate = true;
      });
      if (suggestions == null && !isSilent) _showError(BillsStrings.of(context).suggestionsFailed);
      await _cache.save(fetched);
      return suggestions == null ? _Reload.withoutSuggestions : _Reload.complete;
    } on ForkApiException catch (e) {
      if (mounted) {
        _noteFailure(e);
        if (!isSilent) _tellFailure(e, BillsStrings.of(context).loadFailed);
      }
      return _Reload.failed;
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Null when they could not be loaded. Never throws, as the bills are of use
  /// without them; a server that has none to offer yet has nothing to tell.
  Future<List<BillSuggestion>?> _loadSuggestions(String token) async {
    try {
      final fetched = await _service.fetchSuggestions(accessToken: token);
      return fetched.map(BillSuggestion.tryParse).whereType<BillSuggestion>().toList();
    } on ForkApiException catch (e) {
      return BillsUnavailable.from(e) == null ? null : const [];
    }
  }

  void _noteFailure(ForkApiException error) {
    setState(() {
      _isOffline = error.isNetworkError;
      _unavailable = BillsUnavailable.from(error);
    });
  }

  void _tellFailure(
    ForkApiException error,
    String fallback, {
    ValueChanged<String>? onRefused,
  }) {
    if (BillsUnavailable.from(error) != null) return;
    if (error.isUnsentWrite) return (onRefused ?? _showError)(BillsStrings.of(context).neverSent);

    final isServerFault = (error.statusCode ?? 0) >= 500;
    final reason = isServerFault ? null : error.message;
    final message = error.isUnauthorized ? BillsStrings.of(context).signInAgain : reason;
    (onRefused ?? _showError)(message ?? fallback);
  }

  /// Sends one change at a time and passes its answer to [apply]. Returns the
  /// answer, or null after telling the user what went wrong. A change that is
  /// itself an undo passes [retryUndo], which stays on offer while it fails and
  /// may be sent again whatever the list shows, as it cannot be done twice.
  /// [onRefused] gets the reason, instead of the user, when nothing was changed
  /// and the same can be tried again.
  Future<T?> _send<T>(
    Future<T> Function(String token) request, {
    required Future<void> Function(T answer, String token) apply,
    bool linksPayment = false,
    bool changesSuggestions = false,
    BillDecision? decision,
    VoidCallback? retryUndo,
    ValueChanged<String>? onRefused,
  }) async {
    if (!mounted) return null;
    final isAllowed = _isUpToDate || retryUndo != null;
    if (_isBusy || !isAllowed) {
      onRefused?.call(BillsStrings.of(context).outdated);
      return null;
    }
    if (retryUndo != null) _failedUndo = retryUndo;
    _messengerKey.currentState?.removeCurrentSnackBar();
    final strings = BillsStrings.of(context);
    setState(() {
      _isBusy = true;
      _deciding = decision;
    });
    try {
      final token = await _accessToken(onRefused: onRefused);
      if (token == null) return null;

      final T answer;
      try {
        answer = await request(token).whenComplete(() => _revision++);
      } on ForkApiException catch (e) {
        final mayBeLinked = linksPayment && e.mayHaveSucceeded;
        if (mayBeLinked) unawaited(_publishLinkedPayment(token));
        if (mounted) {
          await _recover(
            e,
            token,
            isUndo: retryUndo != null,
            changesSuggestions: changesSuggestions,
            onRefused: onRefused,
          );
        } else {
          final reason = _reasonAfterLeaving(e, strings);
          _outerMessenger.showSnackBar(SnackBar(content: Text(reason)));
        }
        return null;
      }

      _failedUndo = null;
      if (linksPayment) unawaited(_publishLinkedPayment(token));
      await apply(answer, token);
      if (!_isUpToDate) await _refresh(token: token, isSilent: true);
      return mounted ? answer : null;
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _deciding = null;
        });
      }
    }
  }

  static String _reasonAfterLeaving(ForkApiException error, BillsStrings strings) {
    if (error.mayHaveSucceeded) return strings.outcomeUnknown;
    if (error.isUnsentWrite) return strings.neverSent;
    if (error.isUnauthorized) return strings.signInAgain;
    return strings.paymentRefusal(error.errorCode) ?? error.message ?? strings.actionFailed;
  }

  Future<void> _recover(
    ForkApiException error,
    String token, {
    required bool isUndo,
    required bool changesSuggestions,
    required ValueChanged<String>? onRefused,
  }) async {
    final strings = BillsStrings.of(context);

    // Trying again on the old list could do it twice
    if (error.mayHaveSucceeded) {
      setState(() => _isUpToDate = false);
      final reload = await _refresh(token: token, isSilent: true);
      if (!mounted) return;
      final showsOutcome = switch (reload) {
        _Reload.complete => true,
        _Reload.withoutSuggestions => !changesSuggestions,
        _Reload.failed => false,
      };
      return _showError(showsOutcome ? strings.answerLost : strings.outcomeUnknown);
    }

    final canUndoAgain = error.isUnauthorized || error.wasNeverSent;
    if (isUndo && !canUndoAgain) _failedUndo = null;
    if (BillsUnavailable.from(error) == BillsUnavailable.unsupportedByServer) {
      return (onRefused ?? _showError)(strings.actionUnsupported);
    }

    final refusal = strings.paymentRefusal(error.errorCode);
    final isOutdated = const {'record_not_found', 'invalid_state'}.contains(error.errorCode);
    if (isOutdated || refusal != null) {
      setState(() => _isUpToDate = false);
      final canTryAgain = refusal != null && onRefused != null;
      canTryAgain ? onRefused(refusal) : _showMessage(refusal ?? strings.billChangedElsewhere);
      await _refresh(token: token, isSilent: canTryAgain);
      return;
    }

    // The list is as current as before
    if (!error.wasNeverSent) _noteFailure(error);
    _tellFailure(error, strings.actionFailed, onRefused: onRefused);
  }

  /// A [_send] that answers with the changed bill, which replaces its row.
  Future<Map<String, dynamic>?> _change(
    Future<Map<String, dynamic>> Function(String token) change, {
    bool linksPayment = false,
    BillDecision? decision,
    VoidCallback? retryUndo,
    ValueChanged<String>? onRefused,
  }) {
    return _send(
      change,
      linksPayment: linksPayment,
      decision: decision,
      retryUndo: retryUndo,
      onRefused: onRefused,
      apply: (changed, _) async {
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
      },
    );
  }

  /// A [_change] made from a sheet. Completes with why the sheet has to stay
  /// open, or with null once the page tells what became of it.
  Future<String?> _changeFromSheet(
    Future<Map<String, dynamic>> Function(String token) change, {
    required String done,
  }) async {
    String? refusal;
    final changed = await _change(change, onRefused: (reason) => refusal = reason);
    if (changed != null) _showMessage(done);
    return refusal;
  }

  bool get _changesEnabled => _isUpToDate && !_isOffline && !_isBusy;

  Future<void> _openBill(BillOccurrence bill) async {
    final choice = await showBillSheet(
      context,
      bill: bill,
      now: widget.clock(),
      changesEnabled: _changesEnabled,
    );
    if (choice == null || !mounted) return;

    await switch (choice) {
      BillActionChoice(:final action) => switch (action) {
          BillAction.pay => _pay(bill),
          BillAction.markPaid => _markPaid(bill),
          BillAction.skip => _skip(bill),
          BillAction.snooze => _snooze(bill),
          BillAction.changeAmount => _changeAmount(bill),
          BillAction.reopen => _reopen(bill),
          BillAction.linkTransaction => _linkTransaction(bill),
          BillAction.recordPayment => _recordPayment(bill),
        },
      PaymentActionChoice(:final action, :final payment) => switch (action) {
          PaymentAction.unlink => _unlink(bill, payment),
          PaymentAction.confirmMatch => _confirmMatch(payment),
          PaymentAction.rejectMatch => _rejectMatch(payment),
        },
    };
  }

  Future<void> _linkTransaction(BillOccurrence bill) async {
    final strings = BillsStrings.of(context);
    final picked = await showPaymentPicker(
      context,
      bill: bill,
      load: (query) async {
        final token = await _accessToken();
        if (token == null) throw const ForkApiException(401);
        return _service.fetchCandidates(accessToken: token, id: bill.id, query: query);
      },
    );
    if (picked == null || !mounted) return;

    final changed = await _change(
      (token) => _service.linkTransaction(accessToken: token, id: bill.id, transactionId: picked.id),
      linksPayment: true,
    );
    if (changed != null) _showMessage(strings.paymentLinked);
  }

  Future<void> _recordPayment(BillOccurrence bill) {
    final strings = BillsStrings.of(context);
    return showManualPaymentSheet(
      context,
      bill: bill,
      now: widget.clock(),
      hideAmounts: context.read<PrivacyProvider>().hidden,
      save: (payment) => _changeFromSheet(
        done: strings.paymentRecorded,
        (token) => _service.recordPayment(
          accessToken: token,
          id: bill.id,
          amount: payment.amount,
          paidOn: payment.paidOn,
        ),
      ),
    );
  }

  Future<void> _unlink(BillOccurrence bill, BillPayment payment) async {
    final strings = BillsStrings.of(context);
    final isConfirmed = await _ask(
      title: payment.isLinked ? strings.unlinkQuestion : strings.deletePaymentQuestion,
      text: payment.isLinked ? strings.unlinkHint : strings.deletePaymentHint,
      action: payment.isLinked ? strings.unlink : AppLocalizations.of(context).commonDelete,
    );
    if (!isConfirmed) return;

    final changed = await _change(
      (token) => _service.unlinkPayment(accessToken: token, paymentId: payment.id),
    );
    final unlinked = changed == null ? null : BillOccurrence.tryParse(changed);
    if (unlinked == null) return;

    final done = payment.isLinked ? strings.paymentUnlinked : strings.paymentDeleted;
    if (!unlinked.isClosed) return _showMessage(done);

    // Only a bill its payments had closed reopens by itself
    _showMessage(
      unlinked.state == BillState.paid ? strings.staysPaid(done) : strings.staysSkipped(done),
      action: SnackBarAction(label: strings.reopen, onPressed: () => _reopen(unlinked)),
    );
  }

  Future<void> _confirmMatch(BillPayment payment) async {
    final strings = BillsStrings.of(context);
    final changed = await _change(
      (token) => _service.confirmPayment(accessToken: token, paymentId: payment.id),
      linksPayment: true,
      decision: (id: payment.id, confirms: true),
    );
    if (changed != null) _showMessage(strings.paymentLinked);
  }

  Future<void> _rejectMatch(BillPayment payment) async {
    final strings = BillsStrings.of(context);
    final changed = await _change(
      (token) => _service.rejectPayment(accessToken: token, paymentId: payment.id),
      decision: (id: payment.id, confirms: false),
    );
    if (changed != null) _showMessage(strings.matchRejected);
  }

  Future<void> _confirmSuggestion(BillSuggestion suggestion) async {
    final strings = BillsStrings.of(context);
    final isDone = await _settleSuggestion(
      suggestion,
      (token) => _service.confirmSuggestion(accessToken: token, id: suggestion.id),
      confirms: true,
      // Adding a bill links the payments it already had
      linksPayment: true,
    );
    if (isDone) _showMessage(suggestion.isIncome ? strings.incomeAdded : strings.billAdded);
  }

  Future<void> _dismissSuggestion(BillSuggestion suggestion) async {
    final strings = BillsStrings.of(context);
    final isConfirmed = await _ask(
      title: strings.dismissQuestion(suggestion.name),
      text: strings.dismissHint,
      action: suggestion.isIncome ? strings.notIncome : strings.notABill,
    );
    if (!isConfirmed) return;

    final isDone = await _settleSuggestion(
      suggestion,
      (token) => _service.dismissSuggestion(accessToken: token, id: suggestion.id),
      confirms: false,
    );
    if (isDone) _showMessage(strings.suggestionDismissed);
  }

  Future<bool> _settleSuggestion(
    BillSuggestion settled,
    Future<void> Function(String token) decide, {
    required bool confirms,
    bool linksPayment = false,
  }) async {
    final isDone = await _send<bool>(
      (token) async {
        await decide(token);
        return true;
      },
      linksPayment: linksPayment,
      changesSuggestions: true,
      decision: (id: settled.id, confirms: confirms),
      apply: (_, token) async {
        if (!mounted) return;
        setState(() {
          _suggestions = _suggestions.where((suggestion) => suggestion.id != settled.id).toList();
        });
        await _refresh(token: token, isSilent: true);
      },
    );
    return isDone ?? false;
  }

  Future<bool> _ask({required String title, required String text, required String action}) async {
    final isConfirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return mounted && isConfirmed == true;
  }

  Future<void> _pay(BillOccurrence bill) async {
    final url = bill.paymentUrl;
    if (url == null) return;

    final failed = BillsStrings.of(context).openLinkFailed;
    final opened = await widget.openLink(url);
    if (!opened) _showMessage(failed);
  }

  Future<void> _markPaid(BillOccurrence bill) async {
    final strings = BillsStrings.of(context);
    final changed = await _change((token) => _service.markPaid(accessToken: token, id: bill.id));
    if (changed == null) return;

    final paymentId = changed['recorded_payment_id']?.toString();
    _showMessage(strings.markedPaid, action: _undoAction(() => _undo(bill, paymentId: paymentId)));
  }

  Future<void> _skip(BillOccurrence bill) async {
    final strings = BillsStrings.of(context);
    final changed = await _change((token) => _service.skip(accessToken: token, id: bill.id));
    if (changed != null) _showMessage(strings.billSkipped, action: _undoAction(() => _undo(bill)));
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
    if (!isStillPaid) return _showMessage(strings.reopened);

    final canUnlink = reopened.payments?.isNotEmpty ?? false;
    _showMessage(
      strings.reopenedStillPaid,
      action: canUnlink
          ? SnackBarAction(label: strings.payments, onPressed: () => _openBill(reopened))
          : null,
    );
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

  Future<void> _changeAmount(BillOccurrence bill) {
    final strings = BillsStrings.of(context);
    final hideAmounts = context.read<PrivacyProvider>().hidden;
    return showBillAmountSheet(
      context,
      currency: bill.currency,
      centsPerUnit: bill.centsPerUnit,
      initialCents: hideAmounts ? null : bill.expectedCents,
      save: (amount) => _changeFromSheet(
        done: strings.amountChanged,
        (token) => _service.changeAmount(accessToken: token, id: bill.id, amount: amount),
      ),
    );
  }

  Widget _body(BillsStrings strings) {
    final unavailable = _unavailable;
    if (unavailable != null) {
      return LoadFailedView(
        message: switch (unavailable) {
          BillsUnavailable.previewFeaturesOff => strings.previewFeaturesOff,
          BillsUnavailable.recurringOff => strings.recurringOff,
          BillsUnavailable.unsupportedByServer => strings.unsupportedByServer,
        },
        onRetry: _refresh,
      );
    }

    final rawBills = _rawBills;
    if (rawBills == null) {
      if (_isLoading) return const Center(child: CircularProgressIndicator());
      return LoadFailedView(
        message: _isOffline ? strings.offlineWithoutList : strings.loadFailed,
        onRetry: _refresh,
      );
    }

    final now = widget.clock();
    final bills = rawBills.map(BillOccurrence.tryParse).whereType<BillOccurrence>().toList();
    final overview = BillsOverview.from(bills, now);
    List<Widget> rows(List<BillOccurrence> section) => [
          for (final bill in section)
            _BillRow(key: ValueKey(bill.id), bill: bill, now: now, onTap: () => _openBill(bill)),
        ];

    final matches = suggestedMatches(bills);
    final possibleBills = _suggestions.where((suggestion) => !suggestion.isIncome).toList();
    final possibleIncome = _suggestions.where((suggestion) => suggestion.isIncome).toList();
    List<Widget> suggestionCards(List<BillSuggestion> suggestions) => [
          for (final suggestion in suggestions)
            BillSuggestionCard(
              key: ValueKey(suggestion.id),
              suggestion: suggestion,
              changesEnabled: _changesEnabled,
              deciding: _deciding,
              onConfirm: () => _confirmSuggestion(suggestion),
              onDismiss: () => _dismissSuggestion(suggestion),
            ),
        ];

    final isOutdated = !_isUpToDate && !_isLoading && !_isBusy;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32).aboveSystemBar(context),
        children: [
          if (_isOffline)
            _ListHint(icon: Icons.cloud_off, text: strings.offline)
          else if (isOutdated)
            _ListHint(icon: Icons.sync_problem, text: strings.outdated),
          if (overview.isEmpty && _suggestions.isEmpty) const _NoBills(),
          if (!overview.isEmpty) _LeftHeader(leftByCurrency: overview.leftThisMonthByCurrency),
          _Section(
            title: strings.needsReview,
            rows: [
              for (final match in matches)
                PaymentMatchCard(
                  key: ValueKey(match.payment.id),
                  match: match,
                  changesEnabled: _changesEnabled,
                  deciding: _deciding,
                  onConfirm: () => _confirmMatch(match.payment),
                  onReject: () => _rejectMatch(match.payment),
                ),
            ],
          ),
          if (possibleBills.isNotEmpty)
            ExpansionTile(
              title: Text(strings.possibleBills(possibleBills.length)),
              initiallyExpanded: overview.isEmpty,
              children: suggestionCards(possibleBills),
            ),
          if (possibleIncome.isNotEmpty)
            ExpansionTile(
              title: Text(strings.possibleIncome(possibleIncome.length)),
              initiallyExpanded: overview.isEmpty,
              children: suggestionCards(possibleIncome),
            ),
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
    final isReloading = _isLoading && _rawBills != null;
    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        appBar: AppBar(title: SyncStatusTitle(title: strings.title)),
        body: Column(
          children: [
            if (_isBusy || isReloading) const LinearProgressIndicator(),
            Expanded(child: _body(strings)),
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

class _ListHint extends StatelessWidget {
  final IconData icon;
  final String text;

  const _ListHint({required this.icon, required this.text});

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
          Icon(icon, size: 18, color: palette.textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(color: palette.textSecondary)),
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
                formatMinorUnits(left.cents, currency, perUnit: left.centsPerUnit),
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
          formatMinorUnits(cents, bill.currency, perUnit: bill.centsPerUnit),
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
