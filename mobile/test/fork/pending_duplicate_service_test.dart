import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/pending_duplicate_service.dart';

void main() {
  late List<http.Request> requests;

  PendingDuplicateService serviceAnswering(http.Response response) {
    requests = [];
    return PendingDuplicateService(
      client: MockClient((request) async {
        requests.add(request);
        return response;
      }),
    );
  }

  const booked = {
    'id': 'booked',
    'name': 'RESTAURANT GMBH',
    'date': '2026-11-15',
    'amount_cents': 4600,
    'currency': 'EUR',
  };

  test('reads the suggestion and a page of candidates', () async {
    final service = serviceAnswering(http.Response(
      jsonEncode({
        'transaction': {...booked, 'id': 'hold', 'amount_cents': 4000},
        'in_transfer': true,
        'can_merge': true,
        'can_dismiss': false,
        'suggestion': booked,
        'candidates': [booked],
        'pagination': {'page': 2, 'per_page': 25, 'total_count': 60, 'total_pages': 3},
      }),
      200,
    ));

    final answer = await service.fetch(accessToken: 't', transactionId: 'a/b', page: 2);

    expect(requests.single.method, 'GET');
    expect(requests.single.url.path, '/api/v1/transactions/a%2Fb/pending_duplicate');
    expect(requests.single.url.queryParameters, {'page': '2'});
    expect(answer.pending.id, 'hold');
    expect(answer.pending.amountCents, 4000);
    expect(answer.isInTransfer, isTrue);
    expect(answer.canMerge, isTrue);
    expect(answer.canDismiss, isFalse);
    expect(answer.suggestion?.name, 'RESTAURANT GMBH');
    expect(answer.candidates.single.amountCents, 4600);
    expect(answer.totalPages, 3);
  });

  test('merges into the given booking and returns it', () async {
    final service = serviceAnswering(http.Response(jsonEncode({'id': 'booked', 'name': 'R'}), 200));

    final merged = await service.merge(
      accessToken: 't',
      transactionId: 'hold',
      bookedTransactionId: 'booked',
    );

    expect(requests.single.method, 'POST');
    expect(jsonDecode(requests.single.body), {
      'pending_duplicate': {'posted_transaction_id': 'booked'},
    });
    expect(merged.id, 'booked');
  });

  test('dismisses with a delete', () async {
    final service = serviceAnswering(http.Response('{}', 200));

    await service.dismiss(accessToken: 't', transactionId: 'hold');

    expect(requests.single.method, 'DELETE');
    expect(requests.single.url.path, '/api/v1/transactions/hold/pending_duplicate');
  });

  test('tells a missing transaction from a server without the endpoint', () async {
    Future<ForkApiException> failure(String body) async {
      try {
        await serviceAnswering(http.Response(body, 404)).fetch(accessToken: 't', transactionId: 'x');
      } on ForkApiException catch (e) {
        return e;
      }
      fail('expected a failure');
    }

    final gone = await failure('{"error":"not_found","message":"Transaction not found"}');
    final unsupported = await failure('{"status":404,"error":"Not Found"}');

    expect(PendingDuplicateService.isGone(gone), isTrue);
    expect(PendingDuplicateService.isUnsupported(gone), isFalse);
    expect(PendingDuplicateService.isGone(unsupported), isFalse);
    expect(PendingDuplicateService.isUnsupported(unsupported), isTrue);
  });
}
