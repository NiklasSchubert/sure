import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/insights_feed.dart';
import 'package:sure_mobile/fork/insights_service.dart';

import '../support/insight_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  http.Response listOf(List<String> ids) =>
      http.Response(jsonEncode({'insights': [for (final id in ids) insightJson(id)]}), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});

  InsightsFeed feedOf(Future<http.Response> Function(http.Request request) answer) =>
      InsightsFeed(service: InsightsService(client: MockClient(answer)));

  List<String>? ids(InsightsFeed feed) => feed.insights?.map((insight) => insight.id).toList();

  test('a restart shows the last list to its user only, as not current', () async {
    final first = feedOf((_) async => listOf(['a', 'b']));
    await first.open('user-1');
    expect(ids(first), isNull);
    await first.load('token');
    expect(first.isUpToDate, isTrue);

    final restarted = feedOf((_) async => listOf([]));
    await restarted.open('user-1');
    expect(ids(restarted), ['a', 'b']);
    expect(restarted.isUpToDate, isFalse);

    await restarted.open('user-2');
    expect(ids(restarted), isNull);
  });

  test('keeps nothing for a user it cannot identify', () async {
    final feed = feedOf((_) async => listOf(['a']));
    await feed.open(null);
    await feed.load('token');
    expect(ids(feed), ['a']);

    await feed.open(null);
    expect(ids(feed), isNull);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  test('a load for the previous user does not reach the next one', () async {
    final answer = Completer<http.Response>();
    final feed = feedOf((_) => answer.future);
    await feed.open('user-1');
    final load = feed.load('token');

    await feed.open('user-2');
    answer.complete(listOf(['a']));
    await load;

    expect(ids(feed), isNull);
  });

  test('a load from before an acknowledgement does not bring the insight back', () async {
    final outdated = Completer<http.Response>();
    var loads = 0;
    final feed = feedOf((request) async {
      if (request.method == 'PATCH') return http.Response('', 204);
      loads++;
      if (loads == 2) return outdated.future;
      return listOf(loads == 1 ? ['a', 'b'] : ['b']);
    });
    await feed.open('user-1');
    await feed.load('token');

    final load = feed.load('token');
    await feed.acknowledge('token', 'a');
    expect(ids(feed), ['b']);
    outdated.complete(listOf(['a', 'b']));
    await load;

    expect(ids(feed), ['b']);
    expect(loads, 3);
    final restarted = feedOf((_) async => listOf([]));
    await restarted.open('user-1');
    expect(ids(restarted), ['b']);
  });

  test('an unclear answer makes the list outdated, a refusal does not', () async {
    var status = 403;
    final feed = feedOf(
      (request) async => request.method == 'GET' ? listOf(['a']) : http.Response('{}', status),
    );
    await feed.open('user-1');
    await feed.load('token');

    await expectLater(feed.acknowledge('token', 'a'), throwsA(isA<ForkApiException>()));
    expect(feed.isUpToDate, isTrue);

    status = 502;
    await expectLater(feed.acknowledge('token', 'a'), throwsA(isA<ForkApiException>()));
    expect(feed.isUpToDate, isFalse);
    expect(ids(feed), ['a']);
  });

  test('forgets the list once preview features are off, but not when offline', () async {
    http.Response? answer = listOf(['a']);
    final feed = feedOf((_) async => answer ?? (throw http.ClientException('offline')));
    await feed.open('user-1');
    await feed.load('token');

    answer = null;
    await expectLater(feed.load('token'), throwsA(isA<ForkApiException>()));
    expect(ids(feed), ['a']);

    answer = http.Response('{"error":"feature_disabled"}', 403);
    await expectLater(feed.load('token'), throwsA(isA<ForkApiException>()));
    expect(ids(feed), isNull);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });
}
