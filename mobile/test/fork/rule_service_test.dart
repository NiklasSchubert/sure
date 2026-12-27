import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/rule_service.dart';
import 'package:sure_mobile/fork/strings/rule_strings.dart';

import '../support/rule_fixtures.dart';

void main() {
  late RuleServer server;
  late RuleService service;

  setUp(() {
    server = RuleServer([singleItem(ruleJson('r1'))]);
    service = RuleService(client: MockClient(server.answer));
  });

  final writes = <String, Future<void> Function(RuleService)>{
    'POST rules {"rule":{"name":"A"}}': (s) =>
        s.save(accessToken: 't', id: null, definition: {'name': 'A'}),
    'PATCH rules/r1 {"rule":{"active":true}}': (s) =>
        s.save(accessToken: 't', id: 'r1', definition: {'active': true}),
    'DELETE rules/r1': (s) => s.delete(accessToken: 't', id: 'r1'),
    'DELETE rules/destroy_all': (s) => s.deleteAll(accessToken: 't'),
    'PATCH rule_layout {"items":["rule:r1"]}': (s) =>
        s.saveOrder(accessToken: 't', keys: ['rule:r1']),
    'POST rule_groups {"rule_group":{"name":"G"}}': (s) =>
        s.createGroup(accessToken: 't', name: 'G'),
    'PATCH rule_groups/g {"rule_group":{"name":"H"}}': (s) =>
        s.renameGroup(accessToken: 't', id: 'g', name: 'H'),
    'DELETE rule_groups/g': (s) => s.deleteGroup(accessToken: 't', id: 'g'),
    'PATCH rule_groups/g/reorder {"rule_ids":["r1"]}': (s) =>
        s.saveGroupOrder(accessToken: 't', id: 'g', ruleIds: ['r1']),
    'PATCH rule_groups/g/activation {"active":false}': (s) =>
        s.switchGroup(accessToken: 't', id: 'g', active: false),
    'POST rules/r1/apply': (s) => s.run(accessToken: 't', id: 'r1'),
    'POST rules/apply_all': (s) => s.runAll(accessToken: 't'),
    'POST rules/clear_ai_cache': (s) => s.clearAiCache(accessToken: 't'),
  };
  for (final MapEntry(key: request, value: write) in writes.entries) {
    test('sends $request', () async {
      await write(service);
      expect(server.writes, [request]);
    });
  }

  test('loads one rule', () async {
    server.override = (request) => request.url.path == '/api/v1/rules/r1'
        ? jsonAnswer({'data': ruleJson('r1', version: 'v7')})
        : null;
    expect((await service.fetchRule(accessToken: 't', id: 'r1')).definitionVersion, 'v7');
  });

  test('tells how many rules of a group could not be switched', () async {
    server.override = (_) => jsonAnswer({'unchanged_rule_ids': ['a', 'b']});
    expect(await service.switchGroup(accessToken: 't', id: 'g', active: true), 2);
  });

  test('tells when a rule stayed off', () async {
    server.override = (_) => jsonAnswer(
          {'data': ruleJson('r1', active: false), 'notification_baseline_timed_out': true},
        );
    final saved = await service.save(accessToken: 't', id: 'r1', definition: {'active': true});
    expect((saved.stayedOff, saved.rule.isActive), (true, false));
  });

  group('words for a failure', () {
    const strings = RuleStrings(Locale('en'));

    Future<String> failureOf(http.Response answer) async {
      server.override = (_) => answer;
      try {
        await service.deleteAll(accessToken: 't');
      } on ForkApiException catch (e) {
        return strings.changeFailure(e);
      }
      fail('It succeeded');
    }

    test('an older server lacks the endpoint, a newer one the rule', () async {
      expect(await failureOf(jsonAnswer({'status': 404, 'error': 'Not Found'}, 404)),
          contains('too old'));
      expect(await failureOf(jsonAnswer({'error': 'record_not_found'}, 404)),
          'This no longer exists');
    });

    test('shows the reason of the server, but not of a crash', () async {
      final body = {'error': 'unprocessable_entity', 'message': 'Name is odd'};
      expect(await failureOf(jsonAnswer(body, 422)), 'Name is odd');
      expect(await failureOf(jsonAnswer(body, 500)), 'Could not change the rules');
    });

    test('without an answer it may have worked', () {
      expect(strings.changeFailure(const ForkApiException(null)), contains('It may have worked'));
      expect(
        strings.changeFailure(const ForkApiException.neverSent(isWrite: true)),
        contains('Nothing was saved'),
      );
    });
  });
}
