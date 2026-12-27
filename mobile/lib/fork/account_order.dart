import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/account.dart';
import '../services/log_service.dart';
import 'account_manage_service.dart';
import 'api/fork_api_client.dart';
import 'session.dart';

/// The order in which the user put the accounts of each type.
class AccountOrder extends ChangeNotifier implements LocalData {
  static const _prefsKey = 'fork.account_order.v1';

  static AccountOrder get instance => Session.current.keep(AccountOrder.new);

  final _session = Session.current;
  Map<String, int> _positions = const {};
  int _revision = 0;

  /// Null unless the user's own order says something about the two, which have
  /// to be of the same type. New accounts come last.
  int? compare(Account one, Account other) {
    final position = _positions[one.id];
    final otherPosition = _positions[other.id];
    if (position == null && otherPosition == null) return null;
    if (position == null) return 1;
    return otherPosition == null ? -1 : position.compareTo(otherPosition);
  }

  Future<void> load() async {
    final revision = _revision;
    try {
      final stored = await _session.read(_prefsKey);
      if (stored == null || revision != _revision) return;
      _keep((jsonDecode(stored) as List).cast<String>());
    } catch (e) {
      LogService.instance.warning('AccountOrder', 'Could not load it: ${e.runtimeType}');
    }
  }

  /// Keeps the order as it is when that fails or it changed meanwhile.
  Future<void> refresh(Future<StoredAccountOrder> Function() fetch) async {
    final revision = _revision;
    try {
      final fetched = await fetch();
      if (revision == _revision) await replace(fetched);
    } on ForkApiException catch (e) {
      LogService.instance.warning('AccountOrder', 'Could not refresh it: $e');
    }
  }

  Future<void> replace(StoredAccountOrder order) async {
    // Any other order the web offers is left to it, as the app has its own
    final accountIds = order.isManual ? order.accountIds : const <String>[];
    _keep(accountIds);
    try {
      await _session.write(_prefsKey, jsonEncode(accountIds));
    } catch (e) {
      LogService.instance.warning('AccountOrder', 'Could not save it: ${e.runtimeType}');
    }
  }

  @override
  void clear() => _keep(const []);

  void _keep(List<String> accountIds) {
    _positions = {for (final (index, id) in accountIds.indexed) id: index};
    _revision++;
    notifyListeners();
  }
}
