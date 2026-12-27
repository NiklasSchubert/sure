import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/managed_merchant.dart';
import 'package:sure_mobile/fork/merchant_edit_service.dart';

void main() {
  const shop = {
    'id': 'shop',
    'name': 'Shop',
    'type': 'ProviderMerchant',
    'color': null,
    'website_url': 'shop.example',
    'logo_url': 'https://logo.example/shop.png',
    'has_uploaded_logo': true,
    'source': 'plaid',
  };
  const draft = MerchantDraft(name: 'Shop', color: '#e99537', websiteUrl: '');

  late List<http.Request> requests;

  MerchantEditService serviceAnswering(Object? body, [int status = 200]) {
    requests = [];
    return MerchantEditService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(body == null ? '' : jsonEncode(body), status);
      }),
    );
  }

  test('reads the plain list with every field, and keeps it through the cache format', () async {
    final merchants = await serviceAnswering([shop, {'name': 'No id'}]).fetchAll(accessToken: 't');

    expect(requests.single.url.path, '/api/v1/merchants');
    expect(merchants.single.toJson(), shop);
    expect(merchants.single.isFromProvider, isTrue);
    expect(ManagedMerchant.fromJson(merchants.single.toJson()).toJson(), shop);
  });

  test('a list from a server without the new fields still loads', () async {
    final merchants = await serviceAnswering([
      {'id': 'shop', 'name': 'Shop', 'type': 'FamilyMerchant'},
    ]).fetchAll(accessToken: 't');

    expect(merchants.single.websiteUrl, isNull);
    expect(merchants.single.hasUploadedLogo, isFalse);
    expect(merchants.single.isFromProvider, isFalse);
  });

  test('creates, updates, deletes and merges', () async {
    final body = {
      'merchant': {'name': 'Shop', 'color': '#e99537', 'website_url': ''},
    };

    await serviceAnswering(shop, 201).create(accessToken: 't', draft: draft);
    expect([requests.single.method, requests.single.url.path], ['POST', '/api/v1/merchants']);
    expect(jsonDecode(requests.single.body), body);

    await serviceAnswering(shop).update(accessToken: 't', id: 'a/b', changes: {'name': 'New'});
    expect([requests.single.method, requests.single.url.path], ['PATCH', '/api/v1/merchants/a%2Fb']);
    expect(jsonDecode(requests.single.body), {
      'merchant': {'name': 'New'},
    });

    await serviceAnswering(null, 204).delete(accessToken: 't', id: 'shop');
    expect([requests.single.method, requests.single.url.path], ['DELETE', '/api/v1/merchants/shop']);

    final target = await serviceAnswering(shop)
        .merge(accessToken: 't', targetId: 'shop', sourceIds: ['one', 'two']);
    expect(requests.single.url.path, '/api/v1/merchants/merge');
    expect(jsonDecode(requests.single.body), {
      'target_id': 'shop',
      'source_ids': ['one', 'two'],
    });
    expect(target.id, 'shop');
  });

  test('leaves the color to the server when none was picked', () {
    const uncolored = MerchantDraft(name: 'Shop', color: null, websiteUrl: 'shop.example');

    expect(uncolored.toJson(), {'name': 'Shop', 'website_url': 'shop.example'});
  });

  test('an edit only sends what changed', () {
    const merchant =
        ManagedMerchant(id: 'shop', name: 'Shop', color: '#e99537', websiteUrl: 'shop.example');

    Map<String, dynamic> changes({
      String name = 'Shop',
      String? color = '#e99537',
      String websiteUrl = 'shop.example',
    }) =>
        MerchantDraft(name: name, color: color, websiteUrl: websiteUrl).changesTo(merchant);

    expect(changes(), isEmpty);
    expect(changes(name: 'New'), {'name': 'New'});
    expect(changes(color: '#4da568'), {'color': '#4da568'});
    expect(changes(color: null), isEmpty);
    expect(changes(websiteUrl: ''), {'website_url': ''});
    expect(
      const MerchantDraft(name: 'Shop', color: null, websiteUrl: '')
          .changesTo(const ManagedMerchant(id: 'shop', name: 'Shop')),
      isEmpty,
    );
  });

  test('counts the transactions, or says nothing when it cannot', () async {
    final service = serviceAnswering({
      'transactions': <Object>[],
      'pagination': {'total_count': 3},
    });
    expect(await service.countTransactions(accessToken: 't', id: 'shop'), 3);
    expect(requests.single.url.queryParameters['merchant_id'], 'shop');

    expect(await serviceAnswering({}, 500).countTransactions(accessToken: 't', id: 'x'), isNull);
  });

  test('refusals and unreadable answers are exceptions', () async {
    await expectLater(
      serviceAnswering({'error': 'not_found', 'message': 'Merchant not found'}, 404)
          .delete(accessToken: 't', id: 'x'),
      throwsA(isA<ForkApiException>().having((e) => e.errorCode, 'errorCode', 'not_found')),
    );
    await expectLater(
      serviceAnswering([], 201).create(accessToken: 't', draft: draft),
      throwsA(isA<ForkApiException>()),
    );
  });
}
