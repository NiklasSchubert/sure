import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../services/log_service.dart';
import 'session.dart';

/// The logos that the user's own server delivered, on the phone. Their address
/// changes with the picture, so a stored one is never outdated.
///
/// The files are small and few, so everything here reads and writes at once.
/// Without file access, as on the web, nothing is stored.
class MerchantLogoFiles implements LocalData {
  static const _maxTotalBytes = 20 * 1024 * 1024;

  static MerchantLogoFiles get instance => Session.current.keep(MerchantLogoFiles.new);

  final _session = Session.current;
  final _loading = <Uri, Future<Uint8List>>{};
  Object _filling = Object();

  /// Another object once what is stored was deleted, so what still loads from
  /// before must not be stored anymore. Null when the session is over.
  Object? get filling => _session.isOver ? null : _filling;

  @override
  void clear() => _filling = Object();

  Future<bool> has(Uri uri) async => (await _fileOf(uri))?.existsSync() ?? false;

  /// The stored logo, or what [download] returns, which is stored then if there
  /// is room.
  Future<Uint8List> load(Uri uri, Future<Uint8List> Function() download) =>
      _loading[uri] ??= _load(uri, download).whenComplete(() {
        // Not returned: it would wait for itself
        _loading.remove(uri);
      });

  Future<Uint8List> _load(Uri uri, Future<Uint8List> Function() download) async {
    final startedIn = filling;
    final file = await _fileOf(uri);
    final stored = _attempt(() => file != null && file.existsSync() ? file.readAsBytesSync() : null);
    if (stored != null) return stored;

    final downloaded = await download();
    if (file != null && startedIn != null && startedIn == filling) {
      _attempt(() => _write(file, downloaded));
    }
    return downloaded;
  }

  static void _write(File file, Uint8List logo) {
    file.parent.createSync(recursive: true);
    if (_bytesIn(file.parent) + logo.length > _maxTotalBytes) return;

    // Complete or not there, also when the app is killed meanwhile
    File('${file.path}.part')
      ..writeAsBytesSync(logo)
      ..renameSync(file.path);
  }

  static int _bytesIn(Directory directory) =>
      directory.listSync().whereType<File>().fold(0, (bytes, file) => bytes + file.lengthSync());

  /// Deletes all but the logos at [uris]. False when nothing can be stored.
  Future<bool> keepOnly(Set<Uri> uris) async {
    final directory = await _directory();
    if (directory == null) return false;

    final names = uris.map(_nameOf).toSet();
    final isDone = _attempt(() {
      directory.createSync(recursive: true);
      for (final file in directory.listSync().whereType<File>()) {
        if (!names.contains(path.basename(file.path))) file.deleteSync();
      }
      return true;
    });
    return isDone ?? false;
  }

  static Future<void> deleteAll() async {
    final directory = await _directory();
    if (directory == null) return;
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  }

  static Future<File?> _fileOf(Uri uri) async {
    final directory = await _directory();
    return directory == null ? null : File(path.join(directory.path, _nameOf(uri)));
  }

  static String _nameOf(Uri uri) => const Uuid().v5(Namespace.url.value, uri.toString());

  static Future<Directory?> _directory() async {
    if (kIsWeb) return null;
    try {
      return Directory(path.join(await getDatabasesPath(), 'merchant_logos'));
    } catch (_) {
      // No database plugin on this platform
      return null;
    }
  }

  static T? _attempt<T>(T? Function() access) {
    try {
      return access();
    } on FileSystemException catch (e) {
      LogService.instance.warning('MerchantLogoFiles', 'No access to the stored logos: ${e.osError?.errorCode}');
      return null;
    }
  }
}
