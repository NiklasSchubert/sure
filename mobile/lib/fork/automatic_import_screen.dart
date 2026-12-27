import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'automatic_import.dart';
import 'bank_sync_scope.dart';
import 'busy.dart';
import 'collapsing_page.dart';
import 'import_export_widgets.dart';
import 'import_follower.dart';
import 'import_preview_view.dart';
import 'import_setup.dart';
import 'import_setup_screen.dart';
import 'list_page_parts.dart';
import 'open_link.dart';
import 'sheet_body.dart';
import 'strings/automatic_import_strings.dart';

/// One import: what it will do, and once published what became of it.
class AutomaticImportScreen extends StatefulWidget {
  final String id;

  /// Loaded when missing.
  final AutomaticImport? import;
  final AutomaticImportService service;
  final ImportSetupService setupService;
  final ImportFollower follower;
  final OpenLink openLink;

  const AutomaticImportScreen({
    super.key,
    required this.id,
    this.import,
    required this.service,
    required this.setupService,
    required this.follower,
    this.openLink = openLinkOutside,
  });

  @override
  State<AutomaticImportScreen> createState() => _AutomaticImportScreenState();
}

enum _Action { publish, discard, undo, giveUp }

class _AutomaticImportScreenState extends State<AutomaticImportScreen> with ServerScreen {
  late AutomaticImport? _import = widget.import ?? widget.follower.latestOf(widget.id);
  ForkApiException? _loadError;
  _Action? _running;

  @override
  void initState() {
    super.initState();
    widget.follower.addListener(_onFollowed);
    // One that was running already has to be followed
    final isNew = widget.import?.status == ImportStatus.pending;
    if (!isNew) WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    widget.follower.removeListener(_onFollowed);
    super.dispose();
  }

  void _onFollowed() {
    setState(() {
      if (widget.follower.isFollowing(widget.id)) _import = widget.follower.latestOf(widget.id);
    });
  }

  Future<void> _load() async {
    final token = await accessToken();
    if (!mounted || widget.follower.isFollowing(widget.id)) return;
    setState(() => _loadError = null);
    try {
      if (token == null) throw const ForkApiException(401);
      final loaded = await widget.service.fetch(accessToken: token, id: widget.id);
      // What the follower has heard since is newer
      if (!mounted || widget.follower.isFollowing(widget.id)) return;
      setState(() => _import = loaded);
      widget.follower.followIfUnfinished(accessToken: token, import: loaded);
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  /// Says what went wrong, as the import stays on the page.
  Future<void> _loadAgain() async {
    final strings = AutomaticImportStrings.of(context);
    await _load();
    final error = _loadError;
    if (error != null) showError(strings.failure(error, fallback: strings.loadFailed));
  }

  Future<void> _publish() async {
    if (_running != null) return;
    final strings = AutomaticImportStrings.of(context);
    final doubledCount = _import?.preview?.doubledCount ?? 0;
    if (doubledCount > 0) {
      final confirmed = await confirmAction(
        context,
        title: strings.doubledTitle(doubledCount),
        explanation: strings.doubledExplanation,
        action: strings.publishAnyway,
      );
      if (!confirmed || !mounted || _running != null) return;
    }

    setState(() => _running = _Action.publish);
    final token = await accessToken();
    try {
      // Even when the user leaves meanwhile, it was asked for
      if (token != null) await widget.follower.publish(accessToken: token, id: widget.id);
    } on ForkApiException catch (e) {
      final isUncertain = e.mayHaveSucceeded;
      showError(isUncertain ? strings.publishUncertain : strings.failure(e));
      if (mounted && !isUncertain && !e.wasNeverSent) unawaited(_load());
    } finally {
      if (mounted) setState(() => _running = null);
    }
  }

  Future<void> _discard() async {
    final strings = AutomaticImportStrings.of(context);
    final import = _import;
    await _confirmAndRun(
      _Action.discard,
      title: strings.discardQuestion,
      explanation: import != null && import.isDataCommitted
          ? strings.deleteCommittedExplanation(import.type, import.revertCounts)
          : strings.discardExplanation,
      label: strings.discard,
      request: (token) async {
        try {
          await widget.service.discard(accessToken: token, id: widget.id);
        } on ForkApiException catch (e) {
          // Gone already, as after an earlier try whose answer got lost
          if (e.errorCode != 'record_not_found') rethrow;
        }
        _leave();
      },
    );
  }

  Future<void> _undo(AutomaticImport import) async {
    final strings = AutomaticImportStrings.of(context);
    await _confirmAndRun(
      _Action.undo,
      title: strings.undoQuestion,
      explanation: strings.undoExplanation(import.type, import.revertCounts),
      label: strings.undo,
      uncertain: strings.undoUncertain,
      request: (token) => widget.follower.revert(accessToken: token, import: import),
    );
  }

  Future<void> _giveUp() async {
    final strings = AutomaticImportStrings.of(context);
    await _confirmAndRun(
      _Action.giveUp,
      title: strings.giveUp,
      explanation: strings.giveUpExplanation,
      label: strings.giveUp,
      request: (token) async {
        final cancelled = await widget.service.cancel(accessToken: token, id: widget.id);
        if (mounted) setState(() => _import = cancelled);
      },
    );
  }

  Future<void> _confirmAndRun(
    _Action action, {
    required String title,
    required String explanation,
    required String label,
    String? uncertain,
    required Future<void> Function(String token) request,
  }) async {
    if (_running != null) return;
    final strings = AutomaticImportStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: title,
      explanation: explanation,
      action: label,
      isDestructive: true,
    );
    if (!confirmed || !mounted || _running != null) return;

    setState(() => _running = action);
    final token = await accessToken();
    try {
      if (token != null) await request(token);
    } on ForkApiException catch (e) {
      showError(e.mayHaveSucceeded ? uncertain ?? strings.noAnswer : strings.failure(e));
      if (mounted && !e.wasNeverSent) unawaited(_load());
    } finally {
      if (mounted) setState(() => _running = null);
    }
  }

  Future<void> _setUp() async {
    await Navigator.of(context).push(
      BankSyncScope.route<bool>(
        context,
        (_) => ImportSetupScreen(id: widget.id, service: widget.setupService),
      ),
    );
    if (!mounted) return;
    // What it will do may have changed
    setState(() => _import = null);
    await _load();
  }

  void _leave() {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AutomaticImportStrings.of(context);
    final import = _import;
    final isWaiting =
        import?.status == ImportStatus.pending || import?.status == ImportStatus.failed;
    final hasPreview = import?.preview != null || (import?.counts.isNotEmpty ?? false);
    final isPublishedHere = import != null && (import.permissions.canPublish || import.isSupported);
    if (isPublishedHere && isWaiting && import.isPublishable && hasPreview) {
      return CollapsingPage(
        title: strings.kindName(import.type),
        slivers: [_buildPreview(strings, import)],
        bottomBar: _buildDecision(strings, import),
      );
    }
    return CollapsingPage(
      title: import == null ? strings.title : strings.kindName(import.type),
      slivers: [
        PageFill(
          child: import == null ? _buildUnloaded(strings) : _buildState(strings, import),
        ),
      ],
    );
  }

  Widget _buildUnloaded(AutomaticImportStrings strings) {
    final error = _loadError;
    if (error == null) return const CircularProgressIndicator();
    // One made from a statement or by another program, which the web shows
    if (error.errorCode == 'record_not_found') return _buildWebHint(strings);
    return PageMessage.failed(
      isOffline: error.isNetworkError,
      message: strings.failure(error, fallback: strings.loadFailed),
      onRetry: _load,
    );
  }

  Widget _buildState(AutomaticImportStrings strings, AutomaticImport import) {
    return switch (import.status) {
      ImportStatus.pending || ImportStatus.failed => _buildOpen(strings, import),
      ImportStatus.importing => _buildRunning(strings, import),
      ImportStatus.complete => _buildComplete(strings, import),
      ImportStatus.reverting => _buildRunning(strings, import),
      ImportStatus.revertFailed => PageMessage(
          icon: Icons.error_outline,
          title: strings.revertFailed,
          text: import.error,
          action: import.permissions.canRevert ? _undoButton(strings, import) : _webButton(strings),
        ),
    };
  }

  Widget _webButton(AutomaticImportStrings strings) => FilledButton(
        onPressed: () => openPage(widget.openLink, AutomaticImportService.pageOf(widget.id)),
        child: Text(strings.openWeb),
      );

  Widget _undoButton(AutomaticImportStrings strings, AutomaticImport import) => OutlinedButton(
        onPressed: _running == null ? () => _undo(import) : null,
        child: BusyLabel(strings.undo, isBusy: _running == _Action.undo),
      );

  Widget _discardButton(AutomaticImportStrings strings) => OutlinedButton(
        onPressed: _running == null ? _discard : null,
        child: BusyLabel(strings.discard, isBusy: _running == _Action.discard),
      );

  Widget _buildWebHint(AutomaticImportStrings strings) => PageMessage(
        icon: Icons.open_in_browser,
        title: strings.needsWeb,
        action: _webButton(strings),
      );

  /// One that cannot be published as it is.
  Widget _buildOpen(AutomaticImportStrings strings, AutomaticImport import) {
    final discardButton = import.permissions.canDelete ? _discardButton(strings) : null;
    PageMessage message(IconData icon, String title, {Widget? button}) => PageMessage(
          icon: icon,
          title: title,
          text: import.error,
          action: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: SureSpacing.md,
            children: [if (button != null) button, if (discardButton != null) discardButton],
          ),
        );

    if (!import.isSupported) {
      return message(Icons.open_in_browser, strings.needsWeb, button: _webButton(strings));
    }
    if (!import.permissions.canChange) return message(Icons.lock_outline, strings.noRights);
    final continueButton = FilledButton(
      onPressed: _running == null ? _setUp : null,
      child: Text(strings.continueSetup),
    );
    return message(Icons.help_outline, strings.choicesOpen, button: continueButton);
  }

  Widget _buildRunning(AutomaticImportStrings strings, AutomaticImport import) {
    if (import.permissions.canCancel) {
      return PageMessage(
        icon: Icons.hourglass_empty,
        title: strings.takesLong,
        action: OutlinedButton(
          onPressed: _running == null ? _giveUp : null,
          child: BusyLabel(strings.giveUp, isBusy: _running == _Action.giveUp),
        ),
      );
    }
    if (widget.follower.isOverdue(widget.id)) {
      return PageMessage(
        icon: Icons.hourglass_empty,
        title: strings.takesLong,
        action: widget.follower.isFollowing(widget.id)
            ? null
            : RetryButton(onRetry: _loadAgain),
      );
    }
    return import.status == ImportStatus.reverting
        ? _Running(title: strings.reverting, text: strings.undoingHint)
        : _Running(title: strings.running, text: strings.runningHint);
  }

  Widget _buildComplete(AutomaticImportStrings strings, AutomaticImport import) {
    final summary = _summaryOf(import, strings);

    if (widget.follower.isRefreshing(import)) {
      return _Running(title: strings.updatingData, text: summary);
    }
    final hasOutdatedBalances = widget.follower.hasOutdatedBalances(import);
    return PageMessage(
      icon: Icons.check_circle_outline,
      title: strings.completed,
      text: hasOutdatedBalances ? '$summary\n\n${strings.balancesOverdue}' : summary,
      action: import.permissions.canRevert ? _undoButton(strings, import) : null,
    );
  }

  static String _summaryOf(AutomaticImport import, AutomaticImportStrings strings) {
    final total = import.transactionsCount;
    if (import.type != ImportSummary.transactionImport) {
      return strings.importedRows(import.type, total);
    }
    final added = import.result?.newTransactionsCount ?? 0;
    return added == total ? strings.transactions(total) : strings.importedOf(added, total);
  }

  Widget _buildPreview(
    AutomaticImportStrings strings,
    AutomaticImport import,
  ) {
    final hasFailed = import.status == ImportStatus.failed;
    final preview = import.preview;
    return PageList(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        if (hasFailed)
          ListTile(
            leading: Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error),
            title: Text(
              import.isDataCommitted ? strings.failedAfterwards(import.type) : strings.failedHint,
            ),
            subtitle: Text(import.error ?? strings.actionFailed),
          )
        else
          ListTile(
            title: Text(preview == null ? strings.checkCounts : strings.nothingImportedYet),
            subtitle: switch (strings.sameNamesHint(import.type)) {
              final hint? => Text(hint),
              null => null,
            },
          ),
        if (preview == null)
          ImportCountsView(counts: import.counts)
        else
          ImportPreviewView(
            preview: preview,
            transactionsCount: import.transactionsCount,
            hidesAmounts: context.watch<PrivacyProvider>().hidden,
          ),
      ],
    );
  }

  Widget _buildDecision(AutomaticImportStrings strings, AutomaticImport import) {
    final hasFailed = import.status == ImportStatus.failed;
    final permissions = import.permissions;
    final isBusy = _running != null;
    return Padding(
      padding: const EdgeInsets.all(SureSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SureSpacing.md,
        children: [
          if (!permissions.canPublish) Text(strings.noRights),
          if (permissions.canChange)
            TextButton(
              onPressed: isBusy ? null : _setUp,
              child: Text(strings.changeChoices),
            ),
          SheetButtons(
            children: [
              if (permissions.canDelete) _discardButton(strings),
              FilledButton(
                onPressed: isBusy || !permissions.canPublish ? null : _publish,
                child: BusyLabel(
                  hasFailed ? AppLocalizations.of(context).commonTryAgain : strings.publish,
                  isBusy: _running == _Action.publish,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Running extends StatelessWidget {
  final String title;
  final String text;

  const _Running({required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(SureSpacing.huge),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: SureSpacing.xl),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: SureSpacing.md),
          Text(text, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
