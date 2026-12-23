import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sure_mobile/fork/account_overview.dart';

import 'support/account_entries_harness.dart';

void main() {
  late AccountServer server;

  // The header asks the network itself, which tests answer with an error
  setUp(() => server = AccountServer((_) => http.Response('', 500)));

  Future<void> open(WidgetTester tester, String type) => server.pump(
        tester,
        Scaffold(
          body: AccountOverview(
            account: testAccount(type: type),
            recalculations: server.recalculations,
          ),
        ),
      );

  testWidgets('offers trades only for accounts that can have them', (tester) async {
    await open(tester, 'depository');
    expect(find.text('Balance updates'), findsOneWidget);
    expect(find.text('Trades'), findsNothing);

    await open(tester, 'investment');
    expect(find.text('Trades'), findsOneWidget);
  });

  testWidgets('marks the balance as old until the new one is there', (tester) async {
    server.accounts.recalculated = [testAccount(balance: '1.200,50 €')];
    server.recalculationStatus = 'failed';
    await open(tester, 'depository');
    expect(find.text('1.000,00\u00a0€'), findsOneWidget);

    Future<void> write() => server.recalculations.write(
          accessToken: 'token',
          accountIds: {'acc'},
          request: () => server.client.post(Uri.parse('https://sure.example/api/v1/valuations')),
        );

    await write();
    await tester.pumpAndSettle();
    expect(find.textContaining('may be out of date'), findsOneWidget);
    expect(find.text('1.000,00\u00a0€'), findsOneWidget);

    server.recalculationStatus = 'completed';
    await write();
    await tester.pumpAndSettle();
    expect(find.textContaining('may be out of date'), findsNothing);
    expect(find.text('1.200,50\u00a0€'), findsOneWidget);
  });

  testWidgets('keeps the mark when the new accounts could not be loaded', (tester) async {
    server.accounts
      ..recalculated = [testAccount(balance: '1.200,50 €')]
      ..failsToLoad = true;
    await open(tester, 'loan');

    await server.recalculations.write(
      accessToken: 'token',
      accountIds: {'acc'},
      request: () => server.client.post(Uri.parse('https://sure.example/api/v1/valuations')),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('The loan balance has not been updated yet'), findsOneWidget);
    expect(find.text('1.000,00\u00a0€'), findsOneWidget);
  });
}
