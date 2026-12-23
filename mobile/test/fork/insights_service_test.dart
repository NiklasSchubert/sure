import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/insights_service.dart';

void main() {
  test('sends each request to its endpoint', () async {
    final sent = <String>[];
    final service = InsightsService(client: MockClient((request) async {
      sent.add('${request.method} ${request.url.path}');
      expect(request.headers['Authorization'], 'Bearer token');
      if (request.method == 'GET') return http.Response('{"insights":[{"id":"a"}]}', 200);
      if (request.method == 'POST') return http.Response('{"message":"queued"}', 202);
      return http.Response('', 204);
    }));

    expect(await service.fetchAll(accessToken: 'token'), [{'id': 'a'}]);
    await service.acknowledge(accessToken: 'token', id: 'a/b');
    await service.unacknowledge(accessToken: 'token', id: 'a/b');
    await service.generate(accessToken: 'token');

    expect(sent, [
      'GET /api/v1/insights',
      'PATCH /api/v1/insights/a%2Fb/acknowledge',
      'PATCH /api/v1/insights/a%2Fb/unacknowledge',
      'POST /api/v1/insights/refresh',
    ]);
  });

  test('tells why insights are not available', () {
    InsightsUnavailable? reasonFor(int status, String? code) =>
        InsightsUnavailable.from(ForkApiException(status, errorCode: code));

    expect(reasonFor(403, 'feature_disabled'), InsightsUnavailable.previewFeaturesOff);
    expect(reasonFor(404, 'Not Found'), InsightsUnavailable.unsupportedByServer);
    expect(reasonFor(404, null), InsightsUnavailable.unsupportedByServer);
    expect(reasonFor(404, 'record_not_found'), isNull);
    expect(reasonFor(403, 'forbidden'), isNull);
    expect(reasonFor(500, null), isNull);
  });
}
