import 'dart:io';

import 'package:flutter/widgets.dart';

import 'api/fork_api_client.dart';
import 'import_export_widgets.dart';
import 'phone_files.dart';
import 'strings/import_export_strings.dart';

enum FileDelivery { open, save, share }

/// Downloads a file from the server and hands it to the phone.
mixin FileDeliveryScreen<T extends StatefulWidget> on ServerScreen<T> {
  RunningTransfer? _download;

  RunningTransfer? get runningDownload => _download;

  @override
  void dispose() {
    // Nothing would tell the user what became of it
    _download?.cancellation.cancel();
    super.dispose();
  }

  Future<void> deliver({
    required PhoneFiles files,
    required String filename,
    required String mimeType,
    required FileDelivery delivery,
    required ImportExportStrings strings,
    required Future<void> Function(String accessToken, File target, RunningTransfer transfer) fetch,
  }) async {
    final transfer = RunningTransfer();
    setState(() => _download = transfer);

    File? file;
    var isInOtherApp = false;
    try {
      final token = await accessToken();
      if (token == null) return;
      file = await files.newExport(filename);
      await fetch(token, file, transfer);
      if (!isOnTop) return;
      setState(() => _download = null);

      switch (delivery) {
        case FileDelivery.open:
          isInOtherApp = await _open(file, files: files, mimeType: mimeType, strings: strings);
        case FileDelivery.save:
          final isSaved = await files.save(file, mimeType: mimeType);
          if (isSaved) showMessage(strings.saved);
        case FileDelivery.share:
          await files.share(file, mimeType: mimeType);
          isInOtherApp = true;
      }
    } on TransferCancelledException {
      // The user asked for it
    } on ForkApiException catch (e) {
      showError(e.isNetworkError ? strings.downloadFailed : strings.failure(e));
    } on PhoneFilesException catch (e) {
      showError(strings.fileFailure(e.reason));
    } on FileSystemException {
      showError(strings.fileFailed);
    } finally {
      // That app still reads it; it is deleted later
      if (file != null && !isInOtherApp) await files.delete(file);
      if (mounted) setState(() => _download = null);
    }
  }

  Future<bool> _open(
    File file, {
    required PhoneFiles files,
    required String mimeType,
    required ImportExportStrings strings,
  }) async {
    try {
      await files.open(file, mimeType: mimeType);
      return true;
    } on PhoneFilesException catch (e) {
      final lacksViewer = e.reason == PhoneFilesFailure.unavailable;
      showError(lacksViewer ? strings.noViewer : strings.fileFailure(e.reason));
      return false;
    }
  }
}
