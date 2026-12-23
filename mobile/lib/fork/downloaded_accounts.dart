import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../services/log_service.dart';
import 'session.dart';

/// Whose transactions this phone has downloaded at least once. Until then a
/// list without rows is not known to be empty.
class DownloadedAccounts extends ChangeNotifier implements LocalData {
  static const _prefsKey = 'fork.downloaded_accounts.v1';

  /// Stands for every account.
  static const _all = '*';

  static DownloadedAccounts get instance => Session.current.keep(DownloadedAccounts.new);

  final _session = Session.current;
  final _ids = <String>{};
  Future<void>? _loading;

  /// [accountId] is null for all accounts.
  bool covers(String? accountId) => _ids.contains(_all) || _ids.contains(accountId);

  Future<void> load() => _loading ??= _load();

  void add(String? accountId) {
    if (covers(accountId)) return;
    _ids.add(accountId ?? _all);
    notifyListeners();
    unawaited(_save());
  }

  @override
  void clear() {
    _ids.clear();
    notifyListeners();
  }

  Future<void> _load() async {
    try {
      final stored = await _session.read(_prefsKey);
      if (stored == null) return;
      _ids.addAll((jsonDecode(stored) as List).cast<String>());
      notifyListeners();
    } catch (e) {
      LogService.instance.warning('DownloadedAccounts', 'Could not load them: ${e.runtimeType}');
    }
  }

  Future<void> _save() async {
    try {
      await load();
      await _session.write(_prefsKey, jsonEncode([..._ids]));
    } catch (e) {
      LogService.instance.warning('DownloadedAccounts', 'Could not save them: ${e.runtimeType}');
    }
  }
}
