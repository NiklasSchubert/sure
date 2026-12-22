import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/log_service.dart';

/// The last list the server returned, kept as raw JSON so the screen can open
/// offline.
class BillsCache {
  static const _prefsKey = 'fork.bills.v1';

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
        'BillsCache',
        'Could not load cached bills: ${e.runtimeType}',
      );
      return null;
    }
  }

  Future<void> save(List<Map<String, dynamic>> bills) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(bills));
    } catch (e) {
      LogService.instance.warning(
        'BillsCache',
        'Could not persist bills: ${e.runtimeType}',
      );
    }
  }
}
