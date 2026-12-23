import 'dart:convert';


import '../services/log_service.dart';
import 'session.dart';

/// The last list the server returned, kept as raw JSON so the screen can open
/// offline.
class RecurringCache {
  static const _prefsKey = 'fork.recurring.v1';

  final _session = Session.current;

  Future<List<Map<String, dynamic>>?> load() async {
    try {
      final raw = await _session.read(_prefsKey);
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
      await _session.write(_prefsKey, jsonEncode(series));
    } catch (e) {
      LogService.instance.warning(
        'RecurringCache',
        'Could not persist recurring transactions: ${e.runtimeType}',
      );
    }
  }
}
