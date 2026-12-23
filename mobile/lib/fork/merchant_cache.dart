import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../services/log_service.dart';
import 'api/fork_api_client.dart';
import 'managed_merchant.dart';
import 'merchant_change_publisher.dart';
import 'session.dart';

/// The last merchants the server returned. The transaction list takes its logos
/// from here, as cached transactions only know the merchant's id and name.
class MerchantCache extends ChangeNotifier implements LocalData {
  static const _prefsKey = 'fork.merchants.v1';

  static MerchantCache get instance => Session.current.keep(MerchantCache.new);

  final _session = Session.current;

  Map<String, ManagedMerchant> _byId = const {};
  int _revision = 0;

  List<ManagedMerchant> get merchants => _byId.values.toList();

  ManagedMerchant? find(String? id) => _byId[id];

  /// Changes whose answer got lost, so they may have happened.
  MerchantReplacements unconfirmedReplacements = const {};

  Future<void> load() async {
    final revision = _revision;
    try {
      final raw = await _session.read(_prefsKey);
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
      final encoded = jsonEncode([for (final merchant in merchants) merchant.toJson()]);
      await _session.write(_prefsKey, encoded);
    } catch (e) {
      LogService.instance.warning(
        'MerchantCache',
        'Could not persist merchants: ${e.runtimeType}',
      );
    }
  }

  @override
  void clear() {
    unconfirmedReplacements = const {};
    _keep(const []);
  }

  void _keep(List<ManagedMerchant> merchants) {
    _byId = Map.unmodifiable({for (final merchant in merchants) merchant.id: merchant});
    _revision++;
    notifyListeners();
  }
}
