import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/log_service.dart';

/// The last list the server returned, kept as raw JSON so the screen can open
/// offline.
class RecurringCache {
  static const _prefsKey = 'fork.recurring.v1';

  Future<List<Map<String, dynamic>>?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null) return null;

      final decoded = jsonDecode(raw) as List<dynamic>;
      return [
        for (final item in decoded) Map<String, dynamic>.from(item as Map),
      ];
    } catch (e) {
      LogService.instance.warning(
        'RecurringCache',
        'Could not load cached recurring transactions: ${e.runtimeType}',
      );
      return null;
    }
  }

  Future<void> save(List<Map<String, dynamic>> series) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(series));
    } catch (e) {
      LogService.instance.warning(
        'RecurringCache',
        'Could not persist recurring transactions: ${e.runtimeType}',
      );
    }
  }
}
