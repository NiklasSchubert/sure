import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/bills_service.dart';

import '../support/bills_fixtures.dart';

void main() {
  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  test('pages through the whole list', () async {
    final requestedPages = <String?>[];
    final client = MockClient((request) async {
      expect(request.url.path, '/api/v1/recurring_occurrences');
      final page = request.url.queryParameters['page'];
      requestedPages.add(page);
      return json({
        'recurring_occurrences': [
          {'id': 'b$page'},
        ],
        'pagination': {'page': int.parse(page ?? '1'), 'total_pages': 2},
      });
    });

    final all = await BillsService(client: client).fetchAll(accessToken: 't');

    expect(requestedPages, ['1', '2']);
    expect(all.map((bill) => bill['id']), ['b1', 'b2']);
  });

  group('changes', () {
    Future<http.Request> requestOf(
      Future<Map<String, dynamic>> Function(BillsService service) change,
    ) async {
      late http.Request sent;
      final client = MockClient((request) async {
        sent = request;
        return json({'id': 'b1'});
      });
      expect(await change(BillsService(client: client)), {'id': 'b1'});
      return sent;
    }

    test('mark paid and skip send a POST without a body', () async {
      final paid = await requestOf((s) => s.markPaid(accessToken: 't', id: 'b1'));
      final skipped = await requestOf((s) => s.skip(accessToken: 't', id: 'b1'));

      expect([paid.method, paid.url.path, paid.body],
          ['POST', '/api/v1/recurring_occurrences/b1/mark_paid', '']);
      expect([skipped.method, skipped.url.path, skipped.body],
          ['POST', '/api/v1/recurring_occurrences/b1/skip', '']);
    });

    test('reopen sends only what is to be undone', () async {
      final plain = await requestOf((s) => s.reopen(accessToken: 't', id: 'b1'));
      final undo = await requestOf(
        (s) => s.reopen(accessToken: 't', id: 'b1', discardPaymentId: 'p1', restoreAmount: true),
      );

      expect([plain.method, plain.url.path, plain.body],
          ['POST', '/api/v1/recurring_occurrences/b1/reopen', '']);
      expect(jsonDecode(undo.body), {'discard_payment_id': 'p1', 'restore_amount': true});
    });

    test('snooze sends the day', () async {
      final sent = await requestOf(
        (s) => s.snooze(accessToken: 't', id: 'b1', until: DateTime(2026, 7, 3)),
      );

      expect([sent.method, sent.url.path], ['PATCH', '/api/v1/recurring_occurrences/b1/snooze']);
      expect(jsonDecode(sent.body), {'until': '2026-07-03'});
    });

    test('change amount sends the decimal', () async {
      final sent = await requestOf((s) => s.changeAmount(accessToken: 't', id: 'b1', amount: '12.5'));

      expect([sent.method, sent.url.path],
          ['PATCH', '/api/v1/recurring_occurrences/b1/override_amount']);
      expect(jsonDecode(sent.body), {'amount': '12.5'});
    });
  });

  group('payments', () {
    Future<http.Request> requestOf(Future<Object?> Function(BillsService service) send) async {
      late http.Request sent;
      final client = MockClient((request) async {
        sent = request;
        return json({'id': 'b1'});
      });
      await send(BillsService(client: client));
      return sent;
    }

    test('link and record post to the due date', () async {
      final linked = await requestOf(
        (s) => s.linkTransaction(accessToken: 't', id: 'b1', transactionId: 't1'),
      );
      final recorded = await requestOf(
        (s) => s.recordPayment(accessToken: 't', id: 'b1', amount: '12.5', paidOn: DateTime(2026, 6, 3)),
      );

      expect([linked.method, linked.url.path], ['POST', '/api/v1/recurring_occurrences/b1/payments']);
      expect(jsonDecode(linked.body), {'transaction_id': 't1'});
      expect([recorded.method, recorded.url.path], ['POST', '/api/v1/recurring_occurrences/b1/payments']);
      expect(jsonDecode(recorded.body), {'amount': '12.5', 'paid_on': '2026-06-03'});
    });

    test('unlink, confirm and reject name the payment', () async {
      final sent = [
        await requestOf((s) => s.unlinkPayment(accessToken: 't', paymentId: 'p1')),
        await requestOf((s) => s.confirmPayment(accessToken: 't', paymentId: 'p1')),
        await requestOf((s) => s.rejectPayment(accessToken: 't', paymentId: 'p1')),
      ];

      expect(sent.map((r) => '${r.method} ${r.url.path}'), [
        'DELETE /api/v1/recurring_payments/p1',
        'POST /api/v1/recurring_payments/p1/confirm',
        'POST /api/v1/recurring_payments/p1/reject',
      ]);
    });

    test('suggestions are confirmed and dismissed', () async {
      final sent = [
        await requestOf((s) => s.confirmSuggestion(accessToken: 't', id: 's1')),
        await requestOf((s) => s.dismissSuggestion(accessToken: 't', id: 's1')),
      ];

      expect(sent.map((r) => '${r.method} ${r.url.path}'), [
        'POST /api/v1/recurring_suggestions/s1/confirm',
        'POST /api/v1/recurring_suggestions/s1/dismiss',
      ]);
    });

    test('candidates leave out what cannot be read and search only with a query', () async {
      final requests = <Uri>[];
      final service = BillsService(
        client: MockClient((request) async {
          requests.add(request.url);
          return json({
            'ranked': [transactionJson('t1'), {'id': 'broken'}],
            'others': null,
          });
        }),
      );

      final candidates = await service.fetchCandidates(accessToken: 't', id: 'b1');
      await service.fetchCandidates(accessToken: 't', id: 'b1', query: 'a&b');

      expect(candidates.ranked.map((t) => t.id), ['t1']);
      expect(candidates.others, isEmpty);
      expect(requests.first.path, '/api/v1/recurring_occurrences/b1/payment_candidates');
      expect(requests.map((uri) => uri.queryParameters), [
        <String, String>{},
        {'q': 'a&b'},
      ]);
    });
  });

  test('tells why bills are not available', () {
    BillsUnavailable? reasonFor(http.Response response) =>
        BillsUnavailable.from(ForkApiException.fromResponse(response));

    expect(reasonFor(json({'error': 'feature_disabled'}, 403)), BillsUnavailable.previewFeaturesOff);
    expect(reasonFor(json({'error': 'recurring_disabled'}, 403)), BillsUnavailable.recurringOff);
    expect(reasonFor(json({'status': 404, 'error': 'Not Found'}, 404)), BillsUnavailable.unsupportedByServer);
    expect(reasonFor(http.Response('<html></html>', 404)), BillsUnavailable.unsupportedByServer);
    expect(reasonFor(json({'error': 'record_not_found'}, 404)), isNull);
    expect(reasonFor(json({'error': 'forbidden'}, 403)), isNull);
    expect(BillsUnavailable.from(const ForkApiException(null)), isNull);
  });

  test('reports a missing connection as a network error', () {
    final client = MockClient((_) async => throw http.ClientException('offline'));

    expect(
      BillsService(client: client).skip(accessToken: 't', id: 'b1'),
      throwsA(isA<ForkApiException>().having((e) => e.isNetworkError, 'network', isTrue)),
    );
  });
}
