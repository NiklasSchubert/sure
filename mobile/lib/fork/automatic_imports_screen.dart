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
import 'list_page_parts.dart';
import 'phone_files.dart';
import 'open_link.dart';
import 'strings/automatic_import_strings.dart';

String importStatusText(ImportStatus status, AutomaticImportStrings strings) => switch (status) {
      ImportStatus.pending => strings.waiting,
      ImportStatus.importing => strings.running,
      ImportStatus.complete => strings.completed,
      ImportStatus.failed => strings.failed,
      ImportStatus.reverting => strings.reverting,
      ImportStatus.revertFailed => strings.revertFailed,
    };

/// Uploads a CSV file for an import and lists the earlier transaction imports.
class AutomaticImportsScreen extends StatefulWidget {
  final AutomaticImportService? service;
  final ImportFollower? follower;
  final PhoneFiles files;
  final Future<String?> Function()? accessTokenLoader;
  final OpenLink openLink;

  const AutomaticImportsScreen({
    super.key,
    this.service,
    this.follower,
    this.files = const PhoneFiles(),
    this.accessTokenLoader,
    this.openLink = openLinkOutside,
  });

  @override
  State<AutomaticImportsScreen> createState() => _AutomaticImportsScreenState();
}

class _AutomaticImportsScreenState extends State<AutomaticImportsScreen> with ServerScreen {
  // Providers of files disagree on the type of CSV files, so the name decides
  static const _pickedTypes = [
    'text/*',
    'application/csv',
    'application/vnd.ms-excel',
    'application/octet-stream',
  ];

  late final AutomaticImportService _service = widget.service ?? AutomaticImportService();
  late final ImportFollower _follower = widget.follower ?? ImportFollower.of(context);

  /// Null until loaded once.
  List<ImportSummary>? _imports;
  ForkApiException? _loadError;
  bool _isBusy = false;
  RunningTransfer? _upload;
  int _latestLoad = 0;

  @override
  Future<String?> Function()? get accessTokenLoader => widget.accessTokenLoader;

  @override
  void initState() {
    super.initState();
    _follower.addListener(_onFollowed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _follower.removeListener(_onFollowed);
    _upload?.cancellation.cancel();
    super.dispose();
  }

  void _onFollowed() => setState(() {});

  Future<void> _refresh() async {
    final load = ++_latestLoad;
    final token = await accessToken();
    if (!mounted || load != _latestLoad) return;
    try {
      if (token == null) throw const ForkApiException(401);
      final imports = await _service.fetchLatest(accessToken: token);
      if (!mounted || load != _latestLoad) return;
      setState(() {
        _imports = imports;
        _loadError = null;
      });
      for (final import in imports) {
        unawaited(_follower.catchUp(accessToken: token, listed: import));
      }
    } on ForkApiException catch (e) {
      if (!mounted || load != _latestLoad) return;
      setState(() => _loadError = e);
    }
  }

  Future<void> _pickAndUpload() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final strings = AutomaticImportStrings.of(context);
    PickedFile? picked;
    AutomaticImport? uploaded;
    try {
      picked = await widget.files.pick(
        mimeTypes: _pickedTypes,
        maxBytes: AutomaticImportService.maxBytes,
      );
      if (picked == null || !mounted || !isOnTop) return;
      if (picked.extension != '.csv') return showMessage(strings.wrongType);
      uploaded = await _send(picked, strings);
    } on PhoneFilesException catch (e) {
      showMessage(
        strings.fileFailure(e.reason, maxMegabytes: AutomaticImportService.maxMegabytes),
      );
    } on FileSystemException {
      showMessage(strings.fileFailed);
    } finally {
      if (picked != null) await widget.files.delete(picked.file);
      if (mounted) setState(() => _isBusy = false);
    }
    if (uploaded != null && isOnTop) return _open(uploaded.id, import: uploaded);
    // The server may have stored it although the upload was cancelled or its
    // answer got lost
    if (picked != null && mounted) await _refresh();
  }

  /// Null when it was refused or cancelled, which the user has been told.
  Future<AutomaticImport?> _send(PickedFile picked, AutomaticImportStrings strings) async {
    final token = await accessToken();
    if (token == null || !mounted) return null;

    try {
      return await _uploadTo(null, token, picked);
    } on TransferCancelledException {
      return null;
    } on ForkApiException catch (e) {
      if (e.errorCode != 'account_required') return _refuse(e, strings);
    }

    if (!mounted || !isOnTop) return null;
    final choice = await chooseAccount(
      context,
      accounts: context.read<AccountsProvider>().accounts,
      hint: strings.accountHint,
    );
    if (choice == null || !mounted) return null;

    try {
      return await _uploadTo(choice.accountId, token, picked);
    } on TransferCancelledException {
      return null;
    } on ForkApiException catch (e) {
      return _refuse(e, strings);
    }
  }

  Future<AutomaticImport> _uploadTo(String? accountId, String token, PickedFile picked) async {
    final transfer = RunningTransfer();
    setState(() => _upload = transfer);
    try {
      return await _service.upload(
        accessToken: token,
        picked: picked,
        accountId: accountId,
        onProgress: (progress) => transfer.progress.value = progress,
        cancellation: transfer.cancellation,
      );
    } finally {
      if (mounted) setState(() => _upload = null);
    }
  }

  /// Always completes with null.
  Future<AutomaticImport?> _refuse(
    ForkApiException error,
    AutomaticImportStrings strings,
  ) async {
    final refusal = strings.refusal(error);
    if (refusal == null) {
      final isUncertain = error.mayHaveSucceeded;
      showMessage(isUncertain ? strings.uploadUncertain : strings.failure(error));
      return null;
    }
    if (!mounted || !isOnTop) return null;
    final opensWeb = await confirmAction(
      context,
      title: strings.needsWebTitle,
      explanation: '$refusal ${strings.needsWeb}',
      action: strings.openWeb,
    );
    if (opensWeb && mounted) await openPage(widget.openLink, AutomaticImportService.newImportPage);
    return null;
  }

  Future<void> _open(String id, {AutomaticImport? import}) async {
    await Navigator.of(context).push(
      BankSyncScope.route<void>(
        context,
        (_) => AutomaticImportScreen(
          id: id,
          import: import,
          service: _service,
          follower: _follower,
          accessTokenLoader: widget.accessTokenLoader,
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

    final imports = _imports;
    return CollapsingPage(
      title: strings.title,
      belowHeader: switch (upload) {
        final upload? =>
          TransferBar(transfer: upload, label: strings.uploading, doneLabel: strings.processing),
        null when _isBusy => const LinearProgressIndicator(),
        null => null,
      },
      onRefresh: imports == null ? null : _refresh,
      slivers: imports == null
          ? [PageFill(child: _buildMissing(strings))]
          : _buildList(strings, imports),
    );
  }

  Widget _buildMissing(AutomaticImportStrings strings) {
    final error = _loadError;
    if (error == null) return const CircularProgressIndicator();
    return PageMessage.failed(
      isOffline: error.isNetworkError,
      message: strings.failure(error, fallback: strings.loadFailed),
      onRetry: _refresh,
    );
  }

  List<Widget> _buildList(AutomaticImportStrings strings, List<ImportSummary> imports) {
    final error = _loadError;
    return [
      PageList(
        children: [
          if (error != null)
            PageNotice(
              icon: Icons.cloud_off,
              text: strings.failure(error, fallback: strings.loadFailed),
              onRetry: _refresh,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(SureSpacing.xl, SureSpacing.md, SureSpacing.xl, 0),
            child: Text(strings.explanation),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(SureSpacing.xl, SureSpacing.xl, SureSpacing.xl, 0),
            child: FilledButton.icon(
              onPressed: _isBusy || error != null ? null : _pickAndUpload,
              icon: const Icon(Icons.upload_file),
              label: Text(strings.chooseFile),
            ),
          ),
          if (imports.isEmpty) PageMessage(icon: Icons.upload_file, title: strings.empty),
        ],
      ),
      RowSection.builder(
        title: strings.earlierImports,
        rowCount: imports.length,
        rowBuilder: (_, index) => _buildRow(strings, imports[index]),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: SureSpacing.huge)),
    ];
  }

  Widget _buildRow(AutomaticImportStrings strings, ImportSummary listed) {
    final isFollowed = _follower.isFollowing(listed.id);
    final import = (isFollowed ? _follower.latestOf(listed.id) : null) ?? listed;
    return ListTile(
      leading: const RowIcon(Icons.upload_file),
      title: Text(DateFormat.yMMMd(deviceLocale).add_Hm().format(import.createdAt)),
      subtitle: Text(
        '${importStatusText(import.status, strings)} · ${strings.transactions(import.transactionsCount)}',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: _isBusy ? null : () => _open(import.id),
    );
  }
}
