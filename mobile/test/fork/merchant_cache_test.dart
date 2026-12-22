import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/managed_merchant.dart';
import 'package:sure_mobile/fork/merchant_cache.dart';

void main() {
  const old = ManagedMerchant(id: 'shop', name: 'Old');
  const current = ManagedMerchant(id: 'shop', name: 'Current', logoUrl: 'https://logo.example/a.png');

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('survives a restart', () async {
    await MerchantCache().replace([current]);

    final restarted = MerchantCache();
    expect(restarted.find('shop'), isNull);
    await restarted.load();

    expect(restarted.find('shop')?.logoUrl, 'https://logo.example/a.png');
    expect(restarted.find(null), isNull);
  });

  test('starts empty when the stored list cannot be read', () async {
    SharedPreferences.setMockInitialValues({'fork.merchants.v1': 'broken'});
    final cache = MerchantCache();
    await cache.load();

    expect(cache.merchants, isEmpty);
  });

  test('a refresh that started before a change does not undo it', () async {
    final cache = MerchantCache();
    final slowAnswer = Completer<List<ManagedMerchant>>();
    final refreshing = cache.refresh(() => slowAnswer.future);

    await cache.replace([current]);
    slowAnswer.complete([old]);
    await refreshing;
    expect(cache.find('shop')?.name, 'Current');

    await cache.refresh(() async => [old]);
    expect(cache.find('shop')?.name, 'Old');
  });

  test('a failed refresh keeps the list', () async {
    final cache = MerchantCache();
    await cache.replace([current]);
    await cache.refresh(() async => throw const ForkApiException(null));

    expect(cache.find('shop')?.name, 'Current');
  });
}
