import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/privacy_provider.dart';
import 'api/fork_api_client.dart';
import 'automatic_import.dart';
import 'busy.dart';
import 'import_export_widgets.dart';
import 'import_follower.dart';
import 'import_preview_view.dart';
import 'open_link.dart';
import 'recurring_service.dart';
import 'strings/automatic_import_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';

/// One transaction import: what it will do, and once published what became of
/// it.
class AutomaticImportScreen extends StatefulWidget {
  final String id;

  /// Loaded when missing.
  final AutomaticImport? import;
  final AutomaticImportService service;
  final ImportFollower follower;
  final Future<String?> Function()? accessTokenLoader;
  final OpenLink openLink;

  const AutomaticImportScreen({
    super.key,
    required this.id,
    this.import,
    required this.service,
    required this.follower,
    this.accessTokenLoader,
    this.openLink = openLinkOutside,
  });

  @override
  State<AutomaticImportScreen> createState() => _AutomaticImportScreenState();
}

class _AutomaticImportScreenState extends State<AutomaticImportScreen> with ServerScreen {
  late AutomaticImport? _import = widget.import ?? widget.follower.latestOf(widget.id);
  ForkApiException? _loadError;
  bool _isBusy = false;
  bool _isDiscarding = false;

  @override
  Future<String?> Function()? get accessTokenLoader => widget.accessTokenLoader;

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
    if (error != null) showMessage(strings.failure(error, fallback: strings.loadFailed));
  }

  Future<void> _publish() async {
    if (_isBusy) return;
    final strings = AutomaticImportStrings.of(context);
    final doubledCount = _import?.preview?.doubledCount ?? 0;
    if (doubledCount > 0) {
      final confirmed = await confirmAction(
        context,
        title: strings.doubledTitle(doubledCount),
        explanation: strings.doubledExplanation,
        action: strings.publishAnyway,
      );
      if (!confirmed || !mounted || _isBusy) return;
    }

    setState(() => _isBusy = true);
    final token = await accessToken();
    try {
      // Even when the user leaves meanwhile, it was asked for
      if (token != null) await widget.follower.publish(accessToken: token, id: widget.id);
    } on ForkApiException catch (e) {
      final isUncertain = RecurringService.mayHaveSucceeded(e);
      showMessage(isUncertain ? strings.publishUncertain : strings.failure(e));
      if (mounted && !isUncertain) unawaited(_load());
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _discard() async {
    if (_isBusy) return;
    final strings = AutomaticImportStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.discardQuestion,
      explanation: strings.discardExplanation,
      action: strings.discard,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    setState(() => _isBusy = _isDiscarding = true);
    final token = await accessToken();
    try {
      if (token == null) return;
      await widget.service.discard(accessToken: token, id: widget.id);
      _leave();
    } on ForkApiException catch (e) {
      // Gone already, as after an earlier try whose answer got lost
      if (e.errorCode == 'record_not_found') return _leave();
      showMessage(RecurringService.mayHaveSucceeded(e) ? strings.noAnswer : strings.failure(e));
      if (mounted) unawaited(_load());
    } finally {
      if (mounted) setState(() => _isBusy = _isDiscarding = false);
    }
  }

  void _leave() {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AutomaticImportStrings.of(context);
    final import = _import;
    return Scaffold(
      appBar: AppBar(title: SyncStatusTitle(title: strings.title)),
      body: Column(
        children: [
          Expanded(
            child: import == null ? _buildUnloaded(strings) : _buildImport(strings, import),
          ),
        ],
      ),
    );
  }

  Widget _buildUnloaded(AutomaticImportStrings strings) {
    final error = _loadError;
    if (error == null) return const Center(child: CircularProgressIndicator());
    // One made from a statement or by another program, which the web shows
    if (error.errorCode == 'record_not_found') return _buildWebHint(strings);
    return LoadFailedView(
      message: strings.failure(error, fallback: strings.loadFailed),
      onRetry: _load,
    );
  }

  Widget _buildImport(AutomaticImportStrings strings, AutomaticImport import) {
    final preview = import.preview;
    return switch (import.status) {
      ImportStatus.pending || ImportStatus.failed when import.isPublishable && preview != null =>
        _buildPublishable(strings, import, preview),
      ImportStatus.pending || ImportStatus.failed => _buildWebHint(strings, error: import.error),
      ImportStatus.importing => _buildRunning(strings),
      ImportStatus.complete => _buildComplete(strings, import),
      ImportStatus.reverting => _Notice(icon: Icons.undo, title: strings.reverting),
      ImportStatus.revertFailed => _Notice(
          icon: Icons.error_outline,
          title: strings.revertFailed,
          action: _webButton(strings),
        ),
    };
  }

  Widget _webButton(AutomaticImportStrings strings) => FilledButton(
        onPressed: () => openPage(widget.openLink, AutomaticImportService.pageOf(widget.id)),
        child: Text(strings.openWeb),
      );

  Widget _buildWebHint(AutomaticImportStrings strings, {String? error}) => _Notice(
        icon: Icons.open_in_browser,
        title: strings.needsWeb,
        text: error,
        action: _webButton(strings),
      );

  Widget _buildRunning(AutomaticImportStrings strings) {
    if (widget.follower.isOverdue(widget.id)) {
      return _Notice(
        icon: Icons.hourglass_empty,
        title: strings.takesLong,
        action: widget.follower.isFollowing(widget.id)
            ? null
            : RetryButton(onRetry: _loadAgain),
      );
    }
    return _Notice(title: strings.running, text: strings.runningHint);
  }

  Widget _buildComplete(AutomaticImportStrings strings, AutomaticImport import) {
    final added = import.result?.newTransactionsCount ?? 0;
    final total = import.transactionsCount;
    final summary =
        added == total ? strings.transactions(total) : strings.importedOf(added, total);

    if (widget.follower.isRefreshing(import)) {
      return _Notice(title: strings.updatingData, text: summary);
    }
    final hasOutdatedBalances = widget.follower.hasOutdatedBalances(import);
    return _Notice(
      icon: Icons.check_circle_outline,
      title: strings.completed,
      text: hasOutdatedBalances ? '$summary\n\n${strings.balancesOverdue}' : summary,
    );
  }

  Widget _buildPublishable(
    AutomaticImportStrings strings,
    AutomaticImport import,
    ImportPreview preview,
  ) {
    final hasFailed = import.status == ImportStatus.failed;
    final isDataCommitted = import.isDataCommitted;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              if (hasFailed)
                ListTile(
                  leading: Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error),
                  title: Text(isDataCommitted ? strings.failedAfterwards : strings.failedHint),
                  subtitle: Text(import.error ?? strings.actionFailed),
                )
              else
                ListTile(title: Text(strings.nothingImportedYet)),
              ImportPreviewView(
                preview: preview,
                transactionsCount: import.transactionsCount,
                hidesAmounts: context.watch<PrivacyProvider>().hidden,
              ),
            ],
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                if (!isDataCommitted) ...[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isBusy ? null : _discard,
                      child: BusyLabel(strings.discard, isBusy: _isDiscarding),
                    ),
                  ),
                  const SizedBox(width: 16),
                ],
                Expanded(
                  child: FilledButton(
                    onPressed: _isBusy ? null : _publish,
                    child: BusyLabel(
                      hasFailed ? AppLocalizations.of(context).commonTryAgain : strings.publish,
                      isBusy: _isBusy && !_isDiscarding,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  /// Something is still running when missing.
  final IconData? icon;
  final String title;
  final String? text;
  final Widget? action;

  const _Notice({this.icon, required this.title, this.text, this.action});

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    final text = this.text;
    final action = this.action;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24).aboveSystemBar(context),
        child: Column(
          children: [
            if (icon == null) const CircularProgressIndicator() else Icon(icon, size: 48),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (text != null) ...[
              const SizedBox(height: 8),
              Text(text, textAlign: TextAlign.center),
            ],
            if (action != null) ...[const SizedBox(height: 16), action],
          ],
        ),
      ),
    );
  }
}
