import 'dart:convert';

import '../services/log_service.dart';
import 'session.dart';

/// The last rules the server returned, kept as raw JSON so the screen can open
/// offline.
class RuleCache {
  static const _prefsKey = 'fork.rules.v1';

  final _session = Session.current;

  Future<Map<String, dynamic>?> load() async {
    try {
      final raw = await _session.read(_prefsKey);
      return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
    } catch (e) {
      LogService.instance.warning('RuleCache', 'Could not load cached rules: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> save(Map<String, dynamic> layout) async {
    try {
      await _session.write(_prefsKey, jsonEncode(layout));
    } catch (e) {
      LogService.instance.warning('RuleCache', 'Could not persist rules: ${e.runtimeType}');
    }
  }
}
