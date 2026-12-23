import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_config.dart';
import '../services/log_service.dart';

/// Keeps the request for a new transfer until its answer is known, also when
/// the app is killed before that. Entering the transfer again would book it a
/// second time, sending the very same request does not.
class UnansweredTransferStore {
  static const _prefsKey = 'fork.unanswered_transfer.v1';

  /// Empty when signed in with an API key, which loads no user.
  final String userId;

  const UnansweredTransferStore({required this.userId});

  String get _key => '$_prefsKey:${ApiConfig.baseUrl}:$userId';

  Future<Map<String, Object?>?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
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
    } catch (e) {
      _warn('save', e);
    }
  }

  Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (e) {
      _warn('clear', e);
    }
  }

  static void _warn(String action, Object error) => LogService.instance.warning(
        'UnansweredTransferStore',
        'Could not $action the unanswered transfer: ${error.runtimeType}',
      );
}
