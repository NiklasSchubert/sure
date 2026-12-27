import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/rule_runs_screen.dart';
import 'package:sure_mobile/fork/rule_service.dart';

import '../support/rule_fixtures.dart';
import '../support/rule_pages.dart';

void main() {
  late RuleServer server;
  setUp(() => server = RuleServer([]));

  Future<void> pumpRuns(WidgetTester tester) => pumpRulePage(
        tester,
        RuleRunsScreen(
          service: RuleService(client: MockClient(server.answer)),
          accessTokenLoader: () async => 'token',
        ),
      );

  testWidgets('tells what became of each run', (tester) async {
    Map<String, dynamic> run(String? name, String status, {String? error}) => {
          'rule_id': 'r', 'rule_name': name, 'status': status, 'execution_type': 'scheduled',
          'executed_at': '2026-12-03T10:00:00Z', 'transactions_processed': 9,
          'transactions_modified': 4, 'error_message': error, //
        };
    server.runs = [run('Coffee', 'success'), run(null, 'pending'), run('Rent', 'failed', error: 'Oh no')];
    await pumpRuns(tester);

    expect(find.text('9 checked · 4 changed'), findsOneWidget);
    expect(find.text('9 checked · still running'), findsOneWidget);
    expect(find.text('9 checked · failed'), findsOneWidget);
    expect(find.text('Oh no'), findsOneWidget);
    expect(find.text('Unnamed rule'), findsOneWidget);
    expect(find.textContaining('Scheduled'), findsNWidgets(3));
  });

  testWidgets('without runs it says so', (tester) async {
    await pumpRuns(tester);
    expect(find.text('No runs yet'), findsOneWidget);
  });

  testWidgets('offline it can be tried again', (tester) async {
    server.override = (_) => throw http.ClientException('x');
    await pumpRuns(tester);
    expect(find.text('No connection to the server'), findsOneWidget);

    server.override = null;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('No runs yet'), findsOneWidget);
  });
}
