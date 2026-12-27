import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/accounts_provider.dart';
import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'automatic_import.dart';
import 'automatic_import_screen.dart';
import 'bank_sync_scope.dart';
import 'collapsing_page.dart';
import 'device_locale.dart';
import 'import_export_widgets.dart';
import 'import_follower.dart';
import 'import_kind_sheet.dart';
import 'import_paged_rows.dart';
import 'import_setup.dart';
import 'import_setup_screen.dart';
import 'list_page_parts.dart';
import 'open_link.dart';
import 'paged_entries.dart';
import 'phone_files.dart';
import 'strings/automatic_import_strings.dart';

String importStatusText(ImportStatus status, AutomaticImportStrings strings) => switch (status) {
      ImportStatus.pending => strings.waiting,
      ImportStatus.importing => strings.running,
      ImportStatus.complete => strings.completed,
      ImportStatus.failed => strings.failed,
      ImportStatus.reverting => strings.reverting,
      ImportStatus.revertFailed => strings.revertFailed,
    };

/// Uploads a CSV file for an import and lists the earlier ones.
class AutomaticImportsScreen extends StatefulWidget {
  final AutomaticImportService? service;
  final ImportSetupService? setupService;
  final ImportFollower? follower;
  final PhoneFiles files;
  final OpenLink openLink;

  const AutomaticImportsScreen({
    super.key,
    this.service,
    this.setupService,
    this.follower,
    this.files = const PhoneFiles(),
    this.openLink = openLinkOutside,
  });

  @override
  State<AutomaticImportsScreen> createState() => _AutomaticImportsScreenState();
}

/// What became of an uploaded file: an import that can be published, or one with
/// open questions and the reason for them.
typedef _Upload = ({AutomaticImport? import, ImportSetup? setup, String? reason});

class _AutomaticImportsScreenState extends State<AutomaticImportsScreen> with ServerScreen {
  // Providers of files disagree on the type of CSV files, so the name decides
  static const _pickedTypes = [
    'text/*',
    'application/csv',
    'application/vnd.ms-excel',
    'application/octet-stream',
  ];

  late final AutomaticImportService _service = widget.service ?? AutomaticImportService();
  late final ImportSetupService _setupService = widget.setupService ?? ImportSetupService();
  late final ImportFollower _follower = widget.follower ?? ImportFollower.of(context);

  late final _imports = PagedEntries<ImportSummary, void>(
    loadPage: _loadPage,
    idOf: (import) => import.id,
  )..addListener(_onChanged);
  bool _isBusy = false;
  RunningTransfer? _upload;

  @override
  void initState() {
    super.initState();
    _follower.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _follower.removeListener(_onChanged);
    _upload?.cancellation.cancel();
    _imports.dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {});

  Future<EntryPage<ImportSummary, void>> _loadPage(String accessToken, int page) async {
    final loaded = await _service.fetchPage(accessToken: accessToken, page: page);
    if (mounted) {
      for (final import in loaded.entries) {
        unawaited(_follower.catchUp(accessToken: accessToken, listed: import));
      }
    }
    return loaded;
  }

  Future<void> _refresh() async {
    final token = await accessToken();
    if (!mounted) return;
    token == null ? _imports.fail(const ForkApiException(401)) : await _imports.reload(token);
  }

  Future<void> _loadMore() async {
    final token = await accessToken();
    if (token != null && mounted) await _imports.loadMore(token);
  }

  Future<void> _start() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final strings = AutomaticImportStrings.of(context);
    final ImportKinds kinds;
    try {
      final token = await accessToken();
      if (token == null) return;
      kinds = await _loadKinds(token);
    } on ForkApiException catch (e) {
      return showError(strings.failure(e, fallback: strings.loadFailed));
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
    if (!mounted || !isOnTop) return;

    final choice = await chooseImportKind(context, kinds);
    if (choice == null || !mounted) return;
    final kind = choice.kind;
    if (kind == null) return openPage(widget.openLink, AutomaticImportService.newImportPage);
    await _pickAndUpload(kind, canSetUp: kinds.canSetUp);
  }

  Future<ImportKinds> _loadKinds(String accessToken) async {
    try {
      final allowed = await _setupService.fetchKinds(accessToken: accessToken);
      return (allowed: allowed, canSetUp: true);
    } on ForkApiException catch (e) {
      final isOlderServer = e.statusCode == 404;
      if (!isOlderServer) rethrow;
      return (allowed: const {ImportKind.transactions}, canSetUp: false);
    }
  }

  Future<void> _pickAndUpload(ImportKind kind, {required bool canSetUp}) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final strings = AutomaticImportStrings.of(context);
    PickedFile? picked;
    _Upload? uploaded;
    try {
      picked = await widget.files.pick(
        mimeTypes: _pickedTypes,
        maxBytes: AutomaticImportService.maxBytes,
      );
      if (picked == null || !mounted || !isOnTop) return;
      if (picked.extension != '.csv') return showError(strings.wrongType);
      uploaded = await _send(picked, kind, strings, canSetUp: canSetUp);
    } on PhoneFilesException catch (e) {
      showError(
        strings.fileFailure(e.reason, maxMegabytes: AutomaticImportService.maxMegabytes),
      );
    } on FileSystemException {
      showError(strings.fileFailed);
    } finally {
      if (picked != null) await widget.files.delete(picked.file);
      if (mounted) setState(() => _isBusy = false);
    }
    if (isOnTop) {
      if (uploaded?.import case final import?) return _open(import.id, import: import);
      if (uploaded?.setup case final setup?) return _setUp(setup, reason: uploaded?.reason);
    }
    // The server may have stored it although the upload was cancelled or its
    // answer got lost
    if (picked != null && mounted) await _refresh();
  }

  /// Null when it was refused or cancelled, which the user has been told.
  Future<_Upload?> _send(
    PickedFile picked,
    ImportKind kind,
    AutomaticImportStrings strings, {
    required bool canSetUp,
  }) async {
    final token = await accessToken();
    if (token == null || !mounted) return null;
    try {
      if (kind != ImportKind.transactions) return await _uploadForSetup(kind, null, token, picked);
      return await _sendTransactions(picked, token, strings, canSetUp: canSetUp);
    } on TransferCancelledException {
      return null;
    } on ForkApiException catch (e) {
      await _refuse(e, strings);
      return null;
    }
  }

  Future<_Upload?> _sendTransactions(
    PickedFile picked,
    String token,
    AutomaticImportStrings strings, {
    required bool canSetUp,
  }) async {
    try {
      return await _uploadTransactions(null, token, picked, strings, canSetUp: canSetUp);
    } on ForkApiException catch (e) {
      if (e.errorCode != 'account_required') rethrow;
    }

    if (!mounted || !isOnTop) return null;
    final choice = await chooseAccount(
      context,
      accounts: context.read<AccountsProvider>().accounts,
      hint: strings.accountHint,
    );
    if (choice == null || !mounted) return null;
    return _uploadTransactions(choice.accountId, token, picked, strings, canSetUp: canSetUp);
  }

  /// Leads to questions only for a file that does not explain itself.
  Future<_Upload> _uploadTransactions(
    String? accountId,
    String token,
    PickedFile picked,
    AutomaticImportStrings strings, {
    required bool canSetUp,
  }) async {
    try {
      return await _uploadAsIs(accountId, token, picked);
    } on ForkApiException catch (e) {
      final reason = strings.refusal(e);
      if (reason == null || !canSetUp || !mounted) rethrow;
      return _uploadForSetup(ImportKind.transactions, accountId, token, picked, reason: reason);
    }
  }

  Future<_Upload> _uploadAsIs(String? accountId, String token, PickedFile picked) async {
    final import = await _transfer(
      (transfer) => _service.upload(
        accessToken: token,
        picked: picked,
        accountId: accountId,
        onProgress: (progress) => transfer.progress.value = progress,
        cancellation: transfer.cancellation,
      ),
    );
    return (import: import, setup: null, reason: null);
  }

  Future<_Upload> _uploadForSetup(
    ImportKind kind,
    String? accountId,
    String token,
    PickedFile picked, {
    String? reason,
  }) async {
    final setup = await _transfer(
      (transfer) => _setupService.upload(
        accessToken: token,
        picked: picked,
        kind: kind,
        accountId: accountId,
        onProgress: (progress) => transfer.progress.value = progress,
        cancellation: transfer.cancellation,
      ),
    );
    return (import: null, setup: setup, reason: reason);
  }

  Future<T> _transfer<T>(Future<T> Function(RunningTransfer transfer) upload) async {
    final transfer = RunningTransfer();
    setState(() => _upload = transfer);
    try {
      return await upload(transfer);
    } finally {
      if (mounted) setState(() => _upload = null);
    }
  }

  Future<void> _refuse(ForkApiException error, AutomaticImportStrings strings) async {
    final refusal = strings.refusal(error);
    if (refusal == null) {
      final isUncertain = error.mayHaveSucceeded;
      return showError(isUncertain ? strings.uploadUncertain : strings.failure(error));
    }
    if (!mounted || !isOnTop) return;
    final opensWeb = await confirmAction(
      context,
      title: strings.needsWebTitle,
      explanation: '$refusal ${strings.needsWeb}',
      action: strings.openWeb,
    );
    if (opensWeb && mounted) await openPage(widget.openLink, AutomaticImportService.newImportPage);
  }

  Future<void> _setUp(ImportSetup setup, {required String? reason}) async {
    final isAnswered = await Navigator.of(context).push(
      BankSyncScope.route<bool>(
        context,
        (_) => ImportSetupScreen(
          id: setup.id,
          setup: setup,
          service: _setupService,
          reason: reason,
        ),
      ),
    );
    if (!mounted) return;
    isAnswered == true ? await _open(setup.id) : await _refresh();
  }

  Future<void> _open(String id, {AutomaticImport? import}) async {
    await Navigator.of(context).push(
      BankSyncScope.route<void>(
        context,
        (_) => AutomaticImportScreen(
          id: id,
          import: import,
          service: _service,
          setupService: _setupService,
          follower: _follower,
          openLink: widget.openLink,
        ),
      ),
    );
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AutomaticImportStrings.of(context);
    final upload = _upload;
    final isLoaded = _imports.entries != null;
    return CollapsingPage(
      title: strings.title,
      belowHeader: switch (upload) {
        final upload? =>
          TransferBar(transfer: upload, label: strings.uploading, doneLabel: strings.processing),
        null when _isBusy => const LinearProgressIndicator(),
        null => null,
      },
      onRefresh: isLoaded ? _refresh : null,
      slivers: [
        if (isLoaded) SliverToBoxAdapter(child: _buildStart(strings)),
        ...pagedSlivers(
          context,
          list: _imports,
          strings: strings,
          title: strings.earlierImports,
          emptyIcon: Icons.upload_file,
          emptyText: strings.empty,
          onReload: _refresh,
          onMore: _loadMore,
          rowBuilder: (import) => _buildRow(strings, import),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: SureSpacing.huge)),
      ],
    );
  }

  Widget _buildStart(AutomaticImportStrings strings) {
    final isOffline = _imports.error != null && !_imports.isAppending;
    return Padding(
      padding: const EdgeInsets.fromLTRB(SureSpacing.xl, SureSpacing.md, SureSpacing.xl, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SureSpacing.xl,
        children: [
          Text(strings.explanation),
          FilledButton.icon(
            onPressed: _isBusy || isOffline ? null : _start,
            icon: const Icon(Icons.upload_file),
            label: Text(strings.newImport),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(AutomaticImportStrings strings, ImportSummary listed) {
    final isFollowed = _follower.isFollowing(listed.id);
    final import = (isFollowed ? _follower.latestOf(listed.id) : null) ?? listed;
    final date = DateFormat.yMMMd(deviceLocale).add_Hm().format(import.createdAt);
    final rowsCount = import.transactionsCount;
    return ListTile(
      leading: const RowIcon(Icons.upload_file),
      title: Text('${strings.kindName(import.type)}, $date'),
      subtitle: Text(
        [
          importStatusText(import.status, strings),
          if (rowsCount > 0) strings.rowCount(import.type, rowsCount),
        ].join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: _isBusy ? null : () => _open(import.id),
    );
  }
}
