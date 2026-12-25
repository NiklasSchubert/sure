import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'collapsing_page.dart';
import 'device_locale.dart';
import 'family_export.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'phone_files.dart';
import 'strings/family_export_strings.dart';

enum _Delivery { save, share }

enum _Action { save, share, giveUp, delete }

class FamilyExportsScreen extends StatefulWidget {
  final FamilyExportService? service;
  final PhoneFiles files;
  final Future<String?> Function()? accessTokenLoader;
  final DateTime Function() clock;

  const FamilyExportsScreen({
    super.key,
    this.service,
    this.files = const PhoneFiles(),
    this.accessTokenLoader,
    this.clock = DateTime.now,
  });

  @override
  State<FamilyExportsScreen> createState() => _FamilyExportsScreenState();
}

class _FamilyExportsScreenState extends State<FamilyExportsScreen> with ServerScreen {
  static const _pollInterval = Duration(seconds: 3);

  late final FamilyExportService _service = widget.service ?? FamilyExportService();

  /// Null until loaded once.
  List<FamilyExport>? _exports;
  ForkApiException? _loadError;
  bool _isBusy = false;
  RunningTransfer? _download;
  int _latestLoad = 0;
  Timer? _pollTimer;

  @override
  Future<String?> Function()? get accessTokenLoader => widget.accessTokenLoader;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    // Nothing would tell the user what became of it
    _download?.cancellation.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final token = await accessToken();
    if (!mounted) return;
    if (token == null) {
      setState(() => _loadError = const ForkApiException(401));
      return;
    }
    await _load(token);
  }

  Future<void> _load(String token) async {
    final load = ++_latestLoad;
    _pollTimer?.cancel();
    try {
      final exports = await _service.fetchAll(accessToken: token);
      if (!mounted || load != _latestLoad) return;
      setState(() {
        _exports = exports;
        _loadError = null;
      });
    } on ForkApiException catch (e) {
      if (!mounted || load != _latestLoad) return;
      setState(() => _loadError = e);
    }
    final isWaiting = _exports?.any((export) => export.isInProgress) ?? false;
    if (isWaiting) _pollTimer = Timer(_pollInterval, _refresh);
  }

  /// Puts [change] into the list and loads it again.
  void _apply(String token, List<FamilyExport> Function(List<FamilyExport> exports) change) {
    // A list requested before the change would undo it
    _latestLoad++;
    if (!mounted) return;
    setState(() => _exports = change(_exports ?? const []));
    unawaited(_load(token));
  }

  Future<void> _run(Future<void> Function(String token, FamilyExportStrings strings) action) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final strings = FamilyExportStrings.of(context);
    final token = await accessToken();
    try {
      if (token != null) await action(token, strings);
    } on ForkApiException catch (e) {
      final isUncertain = e.mayHaveSucceeded;
      showMessage(isUncertain ? strings.noAnswer : strings.failure(e));
      if (mounted && !e.wasNeverSent) unawaited(_load(token!));
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _create() async {
    final strings = FamilyExportStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.createTitle,
      explanation: strings.createExplanation,
      action: strings.create,
    );
    if (!confirmed || !mounted) return;

    await _run((token, strings) async {
      final created = await _service.create(accessToken: token);
      _apply(token, (exports) => [created, ...exports.where((export) => export.id != created.id)]);
      showMessage(strings.started);
    });
  }

  Future<void> _giveUp(FamilyExport export) async {
    final strings = FamilyExportStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.markFailed,
      explanation: strings.markFailedQuestion,
      action: strings.markFailed,
    );
    if (!confirmed || !mounted) return;

    await _run((token, _) async {
      final failed = await _service.giveUp(accessToken: token, id: export.id);
      _apply(token, (exports) => [for (final e in exports) e.id == failed.id ? failed : e]);
    });
  }

  Future<void> _delete(FamilyExport export) async {
    final strings = FamilyExportStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.deleteQuestion,
      explanation: strings.deleteExplanation,
      action: AppLocalizations.of(context).commonDelete,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    await _run((token, _) async {
      await _service.delete(accessToken: token, id: export.id);
      _apply(token, (exports) => exports.where((e) => e.id != export.id).toList());
    });
  }

  Future<void> _deliver(FamilyExport export, _Delivery delivery) async {
    if (_isBusy) return;
    final transfer = RunningTransfer();
    setState(() {
      _isBusy = true;
      _download = transfer;
    });
    final strings = FamilyExportStrings.of(context);

    File? file;
    var isShared = false;
    try {
      final token = await accessToken();
      if (token == null) return;
      file = await widget.files.newExport(export.filename);
      await _service.download(
        accessToken: token,
        export: export,
        target: file,
        onProgress: (progress) => transfer.progress.value = progress,
        cancellation: transfer.cancellation,
      );
      if (!isOnTop) return;
      setState(() => _download = null);

      switch (delivery) {
        case _Delivery.save:
          final isSaved = await widget.files.save(file, mimeType: FamilyExportService.mimeType);
          if (isSaved) showMessage(strings.saved);
        case _Delivery.share:
          await widget.files.share(file, mimeType: FamilyExportService.mimeType);
          isShared = true;
      }
    } on TransferCancelledException {
      // The user asked for it
    } on ForkApiException catch (e) {
      showMessage(e.isNetworkError ? strings.downloadFailed : strings.failure(e));
    } on PhoneFilesException catch (e) {
      showMessage(strings.fileFailure(e.reason));
    } on FileSystemException {
      showMessage(strings.fileFailed);
    } finally {
      // The app it was shared with still reads it; it is deleted later
      if (file != null && !isShared) await widget.files.delete(file);
      if (mounted) {
        setState(() {
          _isBusy = false;
          _download = null;
        });
      }
    }
  }

  void _perform(_Action action, FamilyExport export) => unawaited(switch (action) {
        _Action.save => _deliver(export, _Delivery.save),
        _Action.share => _deliver(export, _Delivery.share),
        _Action.giveUp => _giveUp(export),
        _Action.delete => _delete(export),
      });

  @override
  Widget build(BuildContext context) {
    final strings = FamilyExportStrings.of(context);
    final download = _download;
    final canChange = !_isBusy && _exports != null && _loadError == null;

    final exports = _exports;
    return CollapsingPage(
      title: strings.title,
      belowHeader: switch (download) {
        final download? => TransferBar(transfer: download, label: strings.downloading),
        null when _isBusy => const LinearProgressIndicator(),
        null => null,
      },
      onRefresh: exports == null ? null : _refresh,
      floatingActionButton: canChange
          ? FloatingActionButton.extended(
              onPressed: _create,
              icon: const Icon(Icons.add),
              label: Text(strings.newExport),
            )
          : null,
      slivers: exports == null
          ? [PageFill(child: _buildMissing(strings))]
          : _buildList(strings, exports, canChange),
    );
  }

  Widget _buildMissing(FamilyExportStrings strings) {
    final error = _loadError;
    if (error == null) return const CircularProgressIndicator();
    return PageMessage.failed(
      isOffline: error.isNetworkError,
      message: strings.failure(error, fallback: strings.loadFailed),
      onRetry: _refresh,
    );
  }

  List<Widget> _buildList(FamilyExportStrings strings, List<FamilyExport> exports, bool canChange) {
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
          if (exports.isEmpty) PageMessage(icon: Icons.folder_zip_outlined, title: strings.empty),
        ],
      ),
      RowSection.builder(
        rowCount: exports.length,
        rowBuilder: (_, index) => _buildRow(strings, exports[index], canChange),
      ),
    ];
  }

  Widget _buildRow(FamilyExportStrings strings, FamilyExport export, bool canChange) {
    final isStuck = export.isStuck(widget.clock());
    final size = export.byteSize;
    final status = switch (export) {
      _ when isStuck => strings.stuck,
      FamilyExport(isInProgress: true) => strings.inProgress,
      FamilyExport(hasFailed: true) => strings.failed,
      _ when size != null => '${strings.completed} · ${formatFileSize(size)}',
      _ => strings.completed,
    };
    final actions = {
      if (export.isDownloadable) _Action.save: strings.save,
      if (export.isDownloadable) _Action.share: strings.share,
      if (isStuck) _Action.giveUp: strings.markFailed,
      if (!export.isInProgress) _Action.delete: AppLocalizations.of(context).commonDelete,
    };

    return ListTile(
      contentPadding: const EdgeInsets.only(left: SureSpacing.xl, right: SureSpacing.xs),
      leading: RowIcon(switch (export) {
        FamilyExport(isInProgress: true) => Icons.hourglass_empty,
        FamilyExport(hasFailed: true) => Icons.error_outline,
        _ => Icons.folder_zip_outlined,
      }),
      title: Text(DateFormat.yMMMd(deviceLocale).add_Hm().format(export.createdAt)),
      subtitle: Text(status),
      trailing: actions.isEmpty
          ? null
          : PopupMenuButton<_Action>(
              enabled: canChange,
              onSelected: (action) => _perform(action, export),
              itemBuilder: (_) => [
                for (final MapEntry(key: action, value: label) in actions.entries)
                  PopupMenuItem(value: action, child: Text(label)),
              ],
            ),
    );
  }
}
