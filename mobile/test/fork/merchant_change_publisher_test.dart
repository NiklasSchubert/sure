import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bills_cache.dart';
import 'package:sure_mobile/fork/managed_merchant.dart';
import 'package:sure_mobile/fork/merchant_cache.dart';
import 'package:sure_mobile/fork/merchant_change_publisher.dart';
import 'package:sure_mobile/fork/recurring_cache.dart';
import 'package:sure_mobile/models/merchant.dart';

import '../support/category_fakes.dart';
import '../support/merchant_fakes.dart';

void main() {
  const shop = ManagedMerchant(id: 'shop', name: 'Shop', type: 'FamilyMerchant');
  const store = ManagedMerchant(id: 'store', name: 'Store', type: 'FamilyMerchant');
  const synced = ManagedMerchant(id: 'synced', name: 'Synced', type: 'ProviderMerchant');

  late List<String> calls;
  late FakeDatabase database;
  late MerchantCache cache;
  late FakeMerchantsProvider merchantsProvider;
  late MerchantChangePublisher publisher;

  Map<String, dynamic> row(
    String localId,
    String? merchantId, {
    String? name,
    String status = 'synced',
  }) =>
      {
        'local_id': localId,
        'merchant_id': merchantId,
        'merchant_name': name ?? merchantId,
        'sync_status': status,
      };

  Map<String, dynamic> bill(String id, ManagedMerchant merchant, {String? name}) => {
        'id': id,
        'name': name ?? merchant.name,
        'merchant': {'id': merchant.id, 'name': merchant.name},
      };

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    calls = [];
    cache = MerchantCache();
    await cache.replace([shop, store, synced]);
    merchantsProvider = FakeMerchantsProvider(calls)
      ..merchants = [
        for (final m in [shop, store, synced]) Merchant(id: m.id, name: m.name),
      ];
    database = FakeDatabase([
      row('1', 'shop'),
      row('2', 'shop', status: 'pending'),
      row('3', 'store'),
      row('4', null),
      row('5', 'synced'),
    ]);
    publisher = MerchantChangePublisher(
      merchantsProvider: merchantsProvider,
      transactionsProvider: FakeTransactionsProvider(calls),
      cache: cache,
      database: database,
    );
  });

  // With what follows from the server
  Future<void> publish(MerchantReplacements replacements) async {
    await publisher.publish(
      accessToken: 't',
      merchants: withReplacements(cache.merchants, replacements),
      replacements: replacements,
    );
    await pumpEventQueue();
  }

  test('a deleted merchant leaves the cached transactions, uploaded or not', () async {
    await publish({'shop': MerchantReplacement.deleted(shop)});

    expect(database.rows['1'], row('1', null));
    expect(database.rows['2'], row('2', null, status: 'pending'));
    expect(database.rows['3'], row('3', 'store'));
    expect(cache.find('shop'), isNull);
  });

  test('a merged merchant becomes its target and the server is asked again', () async {
    await publish({'shop': const MerchantReplacement.merged(store)});

    expect(database.rows['1'], row('1', 'store', name: 'Store'));
    expect(calls, contains('fetch merchants'));
    expect(calls, containsAllInOrder(['reload transactions', 'sync transactions']));
  });

  test('a provider merchant becomes the copy of the family', () async {
    const copy = ManagedMerchant(id: 'copy', name: 'Ours', type: 'FamilyMerchant');
    await publish({'synced': const MerchantReplacement.saved(copy)});

    expect(database.rows['5'], row('5', 'copy', name: 'Ours'));
    expect(cache.merchants.map((m) => m.id), ['shop', 'store', 'copy']);
    expect(calls, contains('sync transactions'));
  });

  test('a renamed merchant needs no sync', () async {
    await publish({'shop': const MerchantReplacement.saved(ManagedMerchant(id: 'shop', name: 'Corner shop'))});

    expect(database.rows['1'], row('1', 'shop', name: 'Corner shop'));
    expect(calls, isNot(contains('sync transactions')));
  });

  test('a broken local database does not stop the rest', () async {
    database.isBroken = true;
    await publish({'shop': MerchantReplacement.deleted(shop)});

    expect(calls, contains('fetch merchants'));
  });

  test('a transaction that changed meanwhile keeps its new merchant', () async {
    database.beforeReread = (localId) {
      if (localId == '1') database.rows = {...database.rows, '1': row('1', 'store')};
    };
    await publish({'shop': MerchantReplacement.deleted(shop)});

    expect(database.rows['1'], row('1', 'store'));
    expect(database.rows['2']?['merchant_id'], isNull);
  });

  test('waits for a running load, which would bring back the old list', () async {
    merchantsProvider.isLoading = true;
    await publish({'shop': MerchantReplacement.deleted(shop)});
    expect(calls, isNot(contains('fetch merchants')));
    // Everything on this device is up to date all the same
    expect(database.rows['1'], row('1', null));
    calls.clear();

    merchantsProvider.finishLoading();
    await pumpEventQueue();
    expect(calls, ['clear merchants', 'fetch merchants']);
  });

  group('cached bills and recurring series', () {
    Future<List<List<Map<String, dynamic>>?>> cachedAfter(MerchantReplacements replacements) async {
      final series = [
        bill('1', shop),
        bill('2', shop, name: 'Own name'),
        bill('3', synced),
        {'id': '4', 'name': 'No merchant', 'merchant': null},
      ];
      await RecurringCache().save(series);
      await BillsCache().save(series);
      await publish(replacements);
      return [await RecurringCache().load(), await BillsCache().load()];
    }

    test('take over a new name', () async {
      final cached = await cachedAfter({'shop': const MerchantReplacement.saved(ManagedMerchant(id: 'shop', name: 'New'))});

      for (final series in cached) {
        expect(series?.map((s) => s['name']), ['New', 'Own name', 'Synced', 'No merchant']);
        expect(series?[1]['merchant'], {'id': 'shop', 'name': 'New'});
      }
    });

    test('move with a merged merchant, also one from a provider', () async {
      final cached = await cachedAfter({
        'shop': const MerchantReplacement.merged(store),
        'synced': const MerchantReplacement.merged(store),
      });

      for (final series in cached) {
        expect(series?.map((s) => s['name']), ['Store', 'Own name', 'Store', 'No merchant']);
        for (final moved in series!.take(3)) {
          expect(moved['merchant'], {'id': 'store', 'name': 'Store'});
        }
      }
    });

    test('go with a deleted merchant, but stay with one from a provider', () async {
      final cached = await cachedAfter({
        'shop': MerchantReplacement.deleted(shop),
        'synced': MerchantReplacement.deleted(synced),
      });

      for (final series in cached) {
        expect(series?.map((s) => s['id']), ['3', '4']);
      }
    });

    test('go even when a refresh took the merchant from the cache meanwhile', () async {
      await RecurringCache().save([bill('1', shop)]);
      await cache.replace([store, synced]);
      await publish({'shop': MerchantReplacement.deleted(shop)});

      expect(await RecurringCache().load(), isEmpty);
    });

    test('stay when a provider merchant became a copy', () async {
      final cached = await cachedAfter({
        'synced': const MerchantReplacement.saved(ManagedMerchant(id: 'copy', name: 'Ours')),
      });

      for (final series in cached) {
        expect(series?[2]['merchant'], {'id': 'synced', 'name': 'Synced'});
      }
    });
  });

  group('catching up with a loaded list', () {
    Future<void> catchUp(List<ManagedMerchant> loaded) async {
      await publisher.catchUp(accessToken: 't', merchants: loaded);
      await pumpEventQueue();
      merchantsProvider
        ..merchants = [for (final m in loaded) Merchant(id: m.id, name: m.name)]
        ..hasFetched = true;
    }

    test('does nothing when the list is the known one', () async {
      await catchUp([synced, store, shop]);

      expect(calls, isEmpty);
    });

    test('publishes a merge whose answer got lost, once', () async {
      publisher.expect({'shop': const MerchantReplacement.merged(store)});
      await catchUp([store, synced]);
      expect(database.rows['1']?['merchant_id'], 'store');

      calls.clear();
      await catchUp([store, synced]);
      expect(calls, isEmpty);
    });

    test('waits while the merchant still exists', () async {
      publisher.expect({'shop': MerchantReplacement.deleted(shop)});
      await catchUp([shop, store, synced]);
      expect(database.rows['1'], row('1', 'shop'));

      await catchUp([store, synced]);
      expect(database.rows['1']?['merchant_id'], isNull);
    });

    test('finds the copy of a provider merchant by its name', () async {
      publisher.expect({'synced': const MerchantReplacement.saved(ManagedMerchant(id: '', name: 'Ours'))});
      await catchUp([
        shop,
        store,
        const ManagedMerchant(id: 'other', name: 'Ours', type: 'ProviderMerchant'),
        const ManagedMerchant(id: 'copy', name: 'Ours', type: 'FamilyMerchant'),
      ]);

      expect(database.rows['5'], row('5', 'copy', name: 'Ours'));
    });

    test('takes over a new name', () async {
      await catchUp([const ManagedMerchant(id: 'shop', name: 'Corner shop'), store, synced]);

      expect(database.rows['1'], row('1', 'shop', name: 'Corner shop'));
      expect(calls, contains('fetch merchants'));
    });

    test('asks the server when a merchant is gone for an unknown reason', () async {
      await catchUp([store, synced]);

      expect(database.rows['1'], row('1', 'shop'));
      expect(calls, contains('sync transactions'));
    });

    test('leaves a provider alone that has not loaded', () async {
      merchantsProvider
        ..hasFetched = false
        ..merchants = [];
      await catchUp([shop, store, synced]);

      expect(calls, isEmpty);
    });
  });

  test('replacements cover edits, new, merged and removed merchants', () {
    List<String> namesAfter(MerchantReplacements replacements) =>
        withReplacements([shop, store], replacements).map((m) => m.name).toList();

    expect(namesAfter({'shop': const MerchantReplacement.saved(ManagedMerchant(id: 'shop', name: 'New'))}), ['Store', 'New']);
    expect(namesAfter({'new': const MerchantReplacement.saved(ManagedMerchant(id: 'new', name: 'New'))}), ['Shop', 'Store', 'New']);
    expect(namesAfter({'shop': const MerchantReplacement.merged(store)}), ['Store']);
    expect(namesAfter({'shop': MerchantReplacement.deleted(shop)}), ['Store']);
  });
}
