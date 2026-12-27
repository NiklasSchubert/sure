import 'dart:io';

import 'package:flutter/services.dart';

import '../services/log_service.dart';

/// A private copy of a file the user picked. [PhoneFiles.delete] it after use.
class PickedFile {
  final File file;
  final String name;
  final int size;

  const PickedFile({required this.file, required this.name, required this.size});

  /// With the dot, in lower case. Empty when there is none.
  String get extension {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot).toLowerCase();
  }
}

enum PhoneFilesFailure {
  /// The app has no file access on this platform, or the phone has no app for it.
  unavailable,
  tooLarge,

  /// The file could not be read or written.
  failed,
}

class PhoneFilesException implements Exception {
  final PhoneFilesFailure reason;

  const PhoneFilesException(this.reason);
}

/// The phone's own file picker, save dialog, viewers and share sheet. Only Android has
/// the other side of this channel, in `PhoneFilesPlugin.kt`.
///
/// Every method but [delete] and [deleteAll] throws [PhoneFilesException].
class PhoneFiles {
  static const channel = MethodChannel('am.sure.mobile/files');

  const PhoneFiles();

  /// Null when the user picked nothing.
  Future<PickedFile?> pick({required List<String> mimeTypes, required int maxBytes}) async {
    final picked = await _invoke<Map<Object?, Object?>>('pick', {
      'mimeTypes': mimeTypes,
      'maxBytes': maxBytes,
    });
    if (picked == null) return null;
    if (picked case {'path': final String path, 'name': final String name, 'size': final int size}) {
      return PickedFile(file: File(path), name: name, size: size);
    }
    throw const PhoneFilesException(PhoneFilesFailure.failed);
  }

  /// Where to put a file before [open], [save] or [share]. It is deleted after a while
  /// in any case.
  Future<File> newExport(String name) async {
    final path = await _invoke<String>('newExport', {'name': name});
    if (path == null) throw const PhoneFilesException(PhoneFilesFailure.failed);
    return File(path);
  }

  /// False when the user chose no place.
  Future<bool> save(File export, {required String mimeType}) async =>
      await _invoke<bool>('save', {'path': export.path, 'mimeType': mimeType}) ?? false;

  /// Completes once another app has it. [export] stays for a few minutes for that
  /// app. Without one for its type, the reason is [PhoneFilesFailure.unavailable].
  Future<void> open(File export, {required String mimeType}) =>
      _invoke<void>('open', {'path': export.path, 'mimeType': mimeType});

  /// Completes once the share sheet is open. [export] stays for a few minutes
  /// for the app the user chooses.
  Future<void> share(File export, {required String mimeType}) =>
      _invoke<void>('share', {'path': export.path, 'mimeType': mimeType});

  Future<void> delete(File file) async {
    try {
      await _invoke<void>('delete', {'path': file.path});
    } on PhoneFilesException catch (e) {
      LogService.instance.warning('PhoneFiles', 'Could not delete a temporary file: ${e.reason.name}');
    }
  }

  /// Also what is being saved or shared. Never throws.
  Future<void> deleteAll() async {
    try {
      await _invoke<void>('deleteAll', const {});
    } on PhoneFilesException catch (e) {
      // Without the channel there are no files
      if (e.reason == PhoneFilesFailure.unavailable) return;
      LogService.instance.warning('PhoneFiles', 'Could not delete the temporary files: ${e.reason.name}');
    }
  }

  static Future<T?> _invoke<T>(String method, Map<String, Object?> arguments) async {
    try {
      return await channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      throw const PhoneFilesException(PhoneFilesFailure.unavailable);
    } on PlatformException catch (e) {
      throw PhoneFilesException(switch (e.code) {
        'unavailable' => PhoneFilesFailure.unavailable,
        'too_large' => PhoneFilesFailure.tooLarge,
        _ => PhoneFilesFailure.failed,
      });
    }
  }
}
