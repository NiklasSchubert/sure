import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/account_recalculation.dart';
import 'package:sure_mobile/fork/balance_state_hint.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/feedback.dart';
import 'support/account_entries_harness.dart' show FakeAccounts;
import 'support/transfer_fixtures.dart' hide FakeAccountsProvider;

void main() {
  testWidgets('stays until every balance is known to be current', (tester) async {
    final statuses = {'good': 'completed', 'bad': 'syncing'};
    final started = <String>{};
    final client = MockClient((request) async {
      final accountId = request.url.pathSegments[3];
      if (!request.url.path.endsWith('/recalculation')) {
        return http.Response(
          jsonEncode({'balance': '€0.00'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      final isStart = request.method == 'POST' && started.add(accountId);
      final status = isStart ? 'pending' : statuses[accountId];
      return http.Response(
        jsonEncode({'id': accountId, 'status': status, 'in_progress': isStart || status == 'syncing'}),
        200,
      );
    });
    final recalculations = AccountRecalculations(
      accounts: FakeAccounts([account('good'), account('bad')]),
      signedInUser: () => 'me',
      service: RecalculationService(client: client),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: FakeAuthProvider(),
        child: MaterialApp(
          theme: SureTheme.light,
          home: Scaffold(body: BalanceStateHint(recalculations: recalculations)),
        ),
      ),
    );
    expect(find.byType(Text), findsNothing);

    await recalculations.recalculate(accessToken: 't', accountIds: {'good', 'bad'});
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    expect(recalculations.unsettledAccountIds, {'bad'});
    expect(find.textContaining('being recalculated'), findsOneWidget);

    await tester.pump(const Duration(minutes: 2));
    await tester.pump();
    expect(find.text('Some balances may be out of date'), findsOneWidget);

    statuses['bad'] = 'completed';
    started.clear();
    await tester.tap(find.text('Recalculate'));
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('shows that it asks for a recalculation, and when that failed', (tester) async {
    var answer = Completer<http.Response>()..complete(http.Response('{}', 500));
    final recalculations = AccountRecalculations(
      accounts: FakeAccounts([account('bad')]),
      signedInUser: () => 'me',
      service: RecalculationService(client: MockClient((_) => answer.future)),
    );
    await recalculations.recalculate(accessToken: 't', accountIds: {'bad'});
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: FakeAuthProvider(),
        child: MaterialApp(
          theme: SureTheme.light,
          home: Scaffold(body: BalanceStateHint(recalculations: recalculations)),
        ),
      ),
    );

    answer = Completer();
    await tester.tap(find.text('Recalculate'));
    await tester.pump();
    expect(spinnerIn<TextButton>('Recalculate'), findsOneWidget);

    answer.complete(http.Response('{}', 500));
    await tester.pumpAndSettle();
    expect(spinnerIn<TextButton>('Recalculate'), findsNothing);
    expect(
      find.text('The balances could not be recalculated. Try again later.'),
      findsOneWidget,
    );
  });

  testWidgets('is empty where nobody is signed in', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: BalanceStateHint())));

    expect(find.byType(Text), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
