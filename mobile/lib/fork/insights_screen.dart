import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../providers/accounts_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../widgets/sure_card.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'collapsing_page.dart';
import 'device_locale.dart';
import 'insight.dart';
import 'insight_link.dart';
import 'insights_feed.dart';
import 'insights_service.dart';
import 'list_page_parts.dart';
import 'snack_bars.dart';
import 'strings/insight_strings.dart';

class InsightsScreen extends StatefulWidget {
  final InsightsFeed? feed;
  final Future<String?> Function()? accessTokenLoader;

  const InsightsScreen({super.key, this.feed, this.accessTokenLoader});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  static const _messageDuration = Duration(seconds: 4);
  static const _failedUndoDuration = Duration(minutes: 1);

  // The server does not tell when it is done, so the list is loaded again after
  // each of these until it has changed
  static const _checkDelays = [
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  late final InsightsFeed _feed = widget.feed ?? InsightsFeed.instance;

  // The screen's own, so an undo cannot outlive the state it needs
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  // Tells a user who left meanwhile what became of a change
  late ScaffoldMessengerState _outerMessenger;

  // Until then the list can be the previous user's
  late bool _isOpen;

  InsightsUnavailable? _unavailable;
  bool _isLoading = true;
  bool _isOffline = false;
  bool _isBusy = false;
  String? _acknowledgingId;

  bool _isChecking = false;
  Timer? _nextCheck;

  // What the user acknowledged or brought back is not a finding of the check
  final Set<String> _ownChanges = {};

  @override
  void initState() {
    super.initState();
    _isOpen = _feed.holdsListOf(InsightsFeed.ownerOf(context));
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _outerMessenger = ScaffoldMessenger.of(context);
  }

  @override
  void dispose() {
    _nextCheck?.cancel();
    super.dispose();
  }

  Future<void> _initialLoad() async {
    await _feed.open(InsightsFeed.ownerOf(context));
    _isOpen = true;
    await _reload();
  }

  Future<String?> _accessToken() async {
    final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    final token = await loader();
    if (token == null && mounted) _showError(InsightStrings.of(context).signInAgain);
    return token;
  }

  /// Replaces the message on screen, which may offer an undo.
  void _showMessage(String message, {VoidCallback? onUndo}) => _messengerKey.currentState
    ?..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(message), action: _undoAction(onUndo)));

  void _showError(
    String message, {
    VoidCallback? onUndo,
    Duration duration = _messageDuration,
  }) =>
      _messengerKey.currentState
        ?..clearSnackBars()
        ..showError(message, action: _undoAction(onUndo), duration: duration);

  SnackBarAction? _undoAction(VoidCallback? onUndo) => onUndo == null
      ? null
      : SnackBarAction(label: AppLocalizations.of(context).commonUndo, onPressed: onUndo);

  void _showMessageNext(String message) =>
      _messengerKey.currentState?.showSnackBar(SnackBar(content: Text(message)));

  Future<void> _reload() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    final token = await _accessToken();
    if (token != null) await _load(token);
    if (mounted) setState(() => _isLoading = false);
  }

  /// Whether the list is current now. A failure is told unless [isSilent].
  Future<bool> _load(String token, {bool isSilent = false}) async {
    try {
      await _feed.load(token);
      if (mounted) {
        setState(() {
          _unavailable = null;
          _isOffline = false;
        });
      }
      return true;
    } on ForkApiException catch (e) {
      if (mounted) {
        _noteFailure(e);
        if (!isSilent) _tellFailure(e, InsightStrings.of(context).loadFailed);
      }
      return false;
    }
  }

  void _noteFailure(ForkApiException error) {
    setState(() {
      _isOffline = error.isNetworkError;
      _unavailable = InsightsUnavailable.from(error);
    });
  }

  void _tellFailure(ForkApiException error, String fallback, {VoidCallback? onUndo}) {
    if (InsightsUnavailable.from(error) != null) return;

    final strings = InsightStrings.of(context);
    final isServerFault = (error.statusCode ?? 0) >= 500;
    final message = isServerFault ? fallback : _refusal(error, strings, fallback: fallback);
    _showError(message, onUndo: onUndo);
  }

  static String _refusal(ForkApiException error, InsightStrings strings, {String? fallback}) =>
      switch (error.errorCode) {
        _ when error.isUnsentWrite => strings.neverSent,
        _ when error.isUnauthorized => strings.signInAgain,
        'forbidden' => strings.notForGuests,
        _ => error.message ?? fallback ?? strings.actionFailed,
      };

  bool get _changesEnabled => _feed.isUpToDate && !_isOffline && !_isBusy;

  bool _isListed(String id) => _feed.insights?.any((insight) => insight.id == id) ?? false;

  /// Runs one change at a time. The user may have left by the time [change]
  /// runs, so it must not need the context before it sends its request.
  Future<void> _change(Future<void> Function(String token) change) async {
    if (_isBusy || !mounted) return;
    _messengerKey.currentState?.removeCurrentSnackBar();
    setState(() => _isBusy = true);
    try {
      final token = await _accessToken();
      if (token != null) await change(token);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _acknowledge(Insight insight) async {
    if (!_changesEnabled) return;
    final strings = InsightStrings.of(context);
    setState(() => _acknowledgingId = insight.id);
    await _change((token) async {
      _ownChanges.add(insight.id);
      void tellDone() => _showMessage(strings.acknowledged, onUndo: () => _undo(insight));

      try {
        await _feed.acknowledge(token, insight.id);
        if (mounted) tellDone();
      } on ForkApiException catch (e) {
        if (!mounted) return _tellAfterLeaving(e, strings);
        if (!e.mayHaveSucceeded) return _recover(e, token);

        final isCurrent = await _load(token, isSilent: true);
        if (!mounted) return;
        if (!isCurrent) return _showError(strings.outcomeUnknown);
        _isListed(insight.id) ? _showError(strings.actionFailed) : tellDone();
      }
    });
    if (mounted) setState(() => _acknowledgingId = null);
  }

  /// May be sent again whatever the list shows, as it cannot be done twice.
  Future<void> _undo(Insight insight) async {
    if (!mounted) return;
    final strings = InsightStrings.of(context);
    await _change((token) async {
      _ownChanges.add(insight.id);
      void offerAgain(String message) =>
          _showError(message, onUndo: () => _undo(insight), duration: _failedUndoDuration);

      ForkApiException? failure;
      try {
        await _feed.unacknowledge(token, insight.id);
      } on ForkApiException catch (e) {
        if (!mounted) return _tellAfterLeaving(e, strings);
        if (!e.mayHaveSucceeded) {
          final canUndoAgain = e.isUnauthorized || e.wasNeverSent;
          return _recover(e, token, onUndo: canUndoAgain ? () => _undo(insight) : null);
        }
        failure = e;
      }

      final isCurrent = await _load(token, isSilent: true);
      if (!mounted) return;
      if (isCurrent && _isListed(insight.id)) return _showMessage(strings.restored);
      if (failure != null) {
        return offerAgain(isCurrent ? strings.actionFailed : strings.outcomeUnknown);
      }
      _showMessage(isCurrent ? strings.noLongerApplies : strings.restoredNotShown);
    });
  }

  void _tellAfterLeaving(ForkApiException error, InsightStrings strings) {
    final isUncertain = error.mayHaveSucceeded;
    final message = isUncertain ? strings.outcomeUnknown : _refusal(error, strings);
    _outerMessenger.showError(message);
  }

  /// After the server refused a change.
  Future<void> _recover(ForkApiException error, String token, {VoidCallback? onUndo}) async {
    final strings = InsightStrings.of(context);
    if (InsightsService.lacksEndpoint(error)) return _showError(strings.actionUnsupported);

    if (error.errorCode == 'record_not_found') {
      _showError(strings.changedElsewhere);
      await _load(token, isSilent: true);
      return;
    }

    // The list is as current as before
    if (!error.wasNeverSent) _noteFailure(error);
    _tellFailure(error, strings.actionFailed, onUndo: onUndo);
  }

  Future<void> _checkForNew() async {
    if (_isChecking || _isBusy || !mounted) return;
    setState(() => _isChecking = true);
    _ownChanges.clear();

    final strings = InsightStrings.of(context);
    final shownAt = _generationTimes();
    var isQueued = false;
    try {
      final token = await _accessToken();
      if (token == null) return;

      await _feed.generate(token);
      isQueued = true;
      if (!mounted) return;
      _showMessageNext(strings.checkQueued);
      _scheduleCheck(0, shownAt: shownAt);
    } on ForkApiException catch (e) {
      if (!mounted) return _tellAfterLeaving(e, strings);
      if (e.mayHaveSucceeded) {
        setState(() => _isOffline = e.isNetworkError);
        return _showError(strings.checkOutcomeUnknown);
      }
      if (InsightsService.lacksEndpoint(e)) return _showError(strings.actionUnsupported);
      if (!e.wasNeverSent) _noteFailure(e);
      _tellFailure(e, strings.actionFailed);
    } finally {
      if (mounted && !isQueued) setState(() => _isChecking = false);
    }
  }

  Map<String, DateTime?> _generationTimes() => {
        for (final insight in _feed.insights ?? const <Insight>[]) insight.id: insight.generatedAt,
      };

  /// Whether an insight is new, was written again or has expired.
  bool _hasChangedSince(Map<String, DateTime?> shownAt) {
    final listedAt = _generationTimes();
    return {...shownAt.keys, ...listedAt.keys}.difference(_ownChanges).any(
          (id) => shownAt.containsKey(id) != listedAt.containsKey(id) || shownAt[id] != listedAt[id],
        );
  }

  void _scheduleCheck(
    int index, {
    required Map<String, DateTime?> shownAt,
    bool hasChanged = false,
  }) {
    _nextCheck = Timer(_checkDelays[index], () async {
      final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
      final token = await loader();
      final isCurrent = token != null && await _load(token, isSilent: true);
      if (!mounted) return;

      // Insights are written one by one, so the first change is not the last
      final isLast = index == _checkDelays.length - 1;
      final hasChangedNow = hasChanged || (isCurrent && _hasChangedSince(shownAt));
      if (!hasChanged && !isLast) {
        return _scheduleCheck(index + 1, shownAt: shownAt, hasChanged: hasChangedNow);
      }

      final strings = InsightStrings.of(context);
      setState(() => _isChecking = false);
      _showMessageNext(hasChangedNow ? strings.updated : strings.nothingNewYet);
    });
  }

  Widget _buildMissing(InsightStrings strings) {
    final unavailable = _unavailable;
    if (unavailable != null) {
      return PageMessage.failed(
        message: switch (unavailable) {
          InsightsUnavailable.previewFeaturesOff => strings.previewFeaturesOff,
          InsightsUnavailable.unsupportedByServer => strings.unsupportedByServer,
        },
        onRetry: _reload,
      );
    }

    if (_isLoading) return const CircularProgressIndicator();
    return PageMessage.failed(
      isOffline: _isOffline,
      message: _isOffline ? strings.offlineWithoutList : strings.loadFailed,
      onRetry: _reload,
    );
  }

  Widget _buildList(InsightStrings strings, List<Insight> insights, List<Account> accounts) {
    final isOutdated = !_feed.isUpToDate && !_isLoading && !_isBusy;

    return PageList(
      padding: const EdgeInsets.only(bottom: SureSpacing.xl),
      children: [
        if (_isOffline)
          PageNotice(icon: Icons.cloud_off, text: strings.offline)
        else if (isOutdated)
          PageNotice(icon: Icons.sync_problem, text: strings.outdated),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl, vertical: SureSpacing.lg),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: _isChecking || _isOffline || _isBusy ? null : _checkForNew,
              icon: _isChecking ? const BusySpinner(size: 18) : const Icon(Icons.refresh, size: 18),
              label: Text(_isChecking ? strings.checking : strings.checkForNew),
            ),
          ),
        ),
        if (insights.isEmpty)
          PageMessage(
            icon: Icons.lightbulb_outline,
            title: strings.noInsights,
            text: strings.noInsightsDescription,
          ),
        for (final insight in insights)
          _InsightCard(
            key: ValueKey(insight.id),
            insight: insight,
            link: insightLink(
              insight,
              accounts: accounts,
              strings: strings,
              today: DateTime.now(),
            ),
            onAcknowledge: _changesEnabled ? () => _acknowledge(insight) : null,
            isAcknowledging: _acknowledgingId == insight.id,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = InsightStrings.of(context);
    final accounts = context.watch<AccountsProvider?>()?.accounts ?? const <Account>[];
    return ScaffoldMessenger(
      key: _messengerKey,
      child: ListenableBuilder(
        listenable: _feed,
        builder: (_, __) {
          final isShown = _isOpen && _unavailable == null;
          final insights = isShown ? _feed.insights : null;
          // A pull has its own spinner
          final isReloading = _isLoading && _feed.insights != null && !_feed.isUpToDate;
          return CollapsingPage(
            title: strings.title,
            belowHeader: _isBusy || isReloading ? const LinearProgressIndicator() : null,
            onRefresh: insights == null ? null : _reload,
            slivers: [
              if (insights == null)
                PageFill(child: _buildMissing(strings))
              else
                _buildList(strings, insights, accounts),
            ],
          );
        },
      ),
    );
  }
}

class _InsightCard extends StatelessWidget {
  final Insight insight;
  final InsightLink? link;
  final VoidCallback? onAcknowledge;
  final bool isAcknowledging;

  const _InsightCard({
    super.key,
    required this.insight,
    required this.link,
    required this.onAcknowledge,
    required this.isAcknowledging,
  });

  @override
  Widget build(BuildContext context) {
    final strings = InsightStrings.of(context);
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;
    final hidden = context.watch<PrivacyProvider>().hidden;
    final generatedAt = insight.generatedAt;
    final typeName = strings.typeName(insight.type);
    final meta = [
      if (typeName != null) typeName,
      if (generatedAt != null) DateFormat.yMMMd(deviceLocale).format(generatedAt.toLocal()),
    ].join(' · ');
    final target = link;

    return SureCard(
      margin: const EdgeInsets.fromLTRB(SureSpacing.xl, 0, SureSpacing.xl, SureSpacing.lg),
      // The buttons bring room of their own
      padding: const EdgeInsets.all(SureSpacing.xl).copyWith(bottom: SureSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RowIcon(insight.icon),
          const SizedBox(width: SureSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(meta, style: textTheme.bodySmall?.copyWith(color: palette.textSecondary)),
                const SizedBox(height: SureSpacing.xs),
                Text(
                  maskInsightText(insight.title, hidden: hidden),
                  style: textTheme.titleMedium,
                ),
                const SizedBox(height: SureSpacing.xs),
                Text(
                  maskInsightText(insight.body, hidden: hidden),
                  style: textTheme.bodyMedium?.copyWith(color: palette.textSecondary),
                ),
                const SizedBox(height: SureSpacing.md),
                Wrap(
                  spacing: SureSpacing.md,
                  children: [
                    if (target != null)
                      OutlinedButton(
                        onPressed: () => openInsightLink(context, target),
                        child: Text(target.label),
                      ),
                    Tooltip(
                      message: strings.acknowledgeHint,
                      child: TextButton.icon(
                        onPressed: onAcknowledge,
                        icon: isAcknowledging
                            ? const BusySpinner(size: 18)
                            : const Icon(Icons.check, size: 18),
                        label: Text(strings.acknowledge),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
