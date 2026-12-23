import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/log_service.dart';

/// Keeps the request for a new transfer until its answer is known, also when
/// the app is killed before that. Entering the transfer again would book it a
/// second time, sending the very same request does not.
class UnansweredTransferStore {
  static const prefsKey = 'fork.unanswered_transfer.v1';

  /// Of whoever booked it, so that nobody else gets to see it.
  final String userId;

  const UnansweredTransferStore({required this.userId});

  String get _key => '$prefsKey:$userId';

  /// Also those with a server address, as earlier versions stored them.
  Iterable<String> _keysIn(SharedPreferences prefs) => prefs
      .getKeys()
      .where((key) => key.startsWith('$prefsKey:') && key.endsWith(':$userId'))
      .toList();

  Future<Map<String, Object?>?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _keysIn(prefs).firstOrNull;
      final raw = key == null ? null : prefs.getString(key);
      return raw == null ? null : (jsonDecode(raw) as Map).cast<String, Object?>();
    } catch (e) {
      _warn('load', e);
      return null;
    }
  }

  Future<void> save(Map<String, Object?> fields) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(fields));
      await _remove(prefs, _keysIn(prefs).where((key) => key != _key));
    } catch (e) {
      _warn('save', e);
    }
  }

  Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await _remove(prefs, _keysIn(prefs));
    } catch (e) {
      _warn('clear', e);
    }
  }

  static Future<void> _remove(SharedPreferences prefs, Iterable<String> keys) async {
    for (final key in keys) {
      await prefs.remove(key);
    }
  }

  static void _warn(String action, Object error) => LogService.instance.warning(
        'UnansweredTransferStore',
        'Could not $action the unanswered transfer: ${error.runtimeType}',
      );
}
