import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/log_service.dart';
import 'api/fork_api_client.dart';
import 'managed_merchant.dart';
import 'merchant_change_publisher.dart';

/// The last merchants the server returned. The transaction list takes its logos
/// from here, as cached transactions only know the merchant's id and name.
class MerchantCache extends ChangeNotifier {
  static const _prefsKey = 'fork.merchants.v1';

  static final MerchantCache instance = MerchantCache();

  Map<String, ManagedMerchant> _byId = const {};
  int _revision = 0;

  List<ManagedMerchant> get merchants => _byId.values.toList();

  ManagedMerchant? find(String? id) => _byId[id];

  /// Changes whose answer got lost, so they may have happened.
  MerchantReplacements unconfirmedReplacements = const {};

  Future<void> load() async {
    final revision = _revision;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || revision != _revision) return;

      final decoded = jsonDecode(raw) as List<dynamic>;
      _keep([
        for (final json in decoded)
          ManagedMerchant.fromJson(Map<String, dynamic>.from(json as Map)),
      ]);
    } catch (e) {
      LogService.instance.warning(
        'MerchantCache',
        'Could not load cached merchants: ${e.runtimeType}',
      );
    }
  }

  /// Keeps what [fetch] returns, unless the cache changed while it ran. A
  /// failure leaves the cache as it is.
  Future<void> refresh(Future<List<ManagedMerchant>> Function() fetch) async {
    final revision = _revision;
    try {
      final fetched = await fetch();
      if (revision == _revision) await replace(fetched);
    } on ForkApiException catch (e) {
      LogService.instance.warning('MerchantCache', 'Could not refresh merchants: $e');
    }
  }

  Future<void> replace(List<ManagedMerchant> merchants) async {
    _keep(merchants);
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode([for (final merchant in merchants) merchant.toJson()]);
      await prefs.setString(_prefsKey, encoded);
    } catch (e) {
      LogService.instance.warning(
        'MerchantCache',
        'Could not persist merchants: ${e.runtimeType}',
      );
    }
  }

  void _keep(List<ManagedMerchant> merchants) {
    _byId = Map.unmodifiable({for (final merchant in merchants) merchant.id: merchant});
    _revision++;
    notifyListeners();
  }
}
