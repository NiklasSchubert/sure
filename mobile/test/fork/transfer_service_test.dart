import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/transfer_service.dart';

import 'support/transfer_fixtures.dart';

void main() {
  late List<http.Request> requests;

  TransferService serviceAnswering(Object? body, [int status = 200]) {
    requests = [];
    return TransferService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
      }),
    );
  }

  String sent() => '${requests.single.method} ${requests.single.url.path}';

  test('creates a transfer from exactly the given fields', () async {
    final service = serviceAnswering(transferDetailsJson(hasFee: true), 201);

    final created = await service.create(accessToken: 't', fields: {'amount': '0.10'});

    expect(sent(), 'POST /api/v1/transfers');
    expect(jsonDecode(requests.single.body), {
      'transfer': {'amount': '0.10'},
    });
    expect(created.outflow?.amountCents, 10000);
    expect(created.inflow?.accountName, 'Savings');
    expect(created.fees.single.amountCents, 150);
    expect(created.transactions.map((transaction) => transaction.id), ['transfer-out', 'transfer-in']);
    expect(created.fees.single.accountId, 'Checking');
  });

  test('reads a transfer with a side the user cannot see', () async {
    final service = serviceAnswering(transferDetailsJson(hidesInflow: true, canUpdate: false));

    final details = await service.fetchDetails(accessToken: 't', id: 'a/b');

    expect(requests.single.url.path, '/api/v1/transfers/a%2Fb/details');
    expect(details.inflow, isNull);
    expect((details.canUpdate, details.canRemove), (false, true));
  });

  test('changes only the given details', () async {
    final service = serviceAnswering(transferDetailsJson());

    await service.updateDetails(accessToken: 't', id: 'x', fields: {'category_id': null});

    expect(sent(), 'PATCH /api/v1/transfers/x/details');
    expect(jsonDecode(requests.single.body), {
      'transfer': {'category_id': null},
    });
  });

  test('says what is left after a removal', () async {
    final service = serviceAnswering({
      'transactions': [transactionJson('out')],
      'removed_transaction_ids': ['fee'],
    });

    final removal = await service.remove(accessToken: 't', id: 'x');

    expect(sent(), 'DELETE /api/v1/transfers/x');
    expect(removal.transactions.single.id, 'out');
    expect(removal.removedTransactionIds, ['fee']);
  });

  test('finds the rate of a day', () async {
    final service = serviceAnswering({'from': 'EUR', 'to': 'USD', 'date': '2026-12-01', 'rate': '1.1623'});

    final rate = await service.findRate(accessToken: 't', from: 'EUR', to: 'USD', date: '2026-12-01');

    expect(rate, '1.1623');
    expect(requests.single.url.queryParameters, {'from': 'EUR', 'to': 'USD', 'date': '2026-12-01'});
  });

  test('tells a missing rate from a server that cannot look one up', () async {
    Future<String?> find(TransferService service) =>
        service.findRate(accessToken: 't', from: 'EUR', to: 'USD', date: '2026-12-01');

    expect(await find(serviceAnswering({'error': 'exchange_rate_unavailable'}, 404)), isNull);
    await expectLater(
      find(serviceAnswering({'status': 404, 'error': 'Not Found'}, 404)),
      throwsA(isA<ForkApiException>()),
    );
  });

  test('tells a missing transfer from a server without the endpoint', () {
    const gone = ForkApiException(404, errorCode: 'record_not_found');
    const accountGone = ForkApiException(404, errorCode: 'not_found');
    const unsupported = ForkApiException(404, errorCode: 'Not Found');

    for (final error in [gone, accountGone]) {
      expect((TransferService.isGone(error), TransferService.isUnsupported(error)), (true, false));
    }
    expect(
      (TransferService.isGone(unsupported), TransferService.isUnsupported(unsupported)),
      (false, true),
    );
  });
}
