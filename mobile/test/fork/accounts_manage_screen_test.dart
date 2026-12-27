import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_order.dart';
import 'package:sure_mobile/fork/accounts_manage_screen.dart';

import '../support/messages.dart';
import 'support/account_entries_harness.dart';
import 'support/managed_account_fixtures.dart';
import 'support/transfer_fixtures.dart' show account;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Map<String, dynamic> order(List<String> ids, {bool isManual = true}) => {
        'manual': isManual,
        'account_ids': {'depository': ids},
      };

  AccountManageServer backendWith({bool isOrderSaved = true, bool isManual = true}) =>
      AccountManageServer()
        ..override = (request) {
          if (request.url.path == '/api/v1/accounts') {
            return jsonResponse({
              'accounts': [
                accountDetails(id: 'a', changes: {'name': 'Alpha'}),
                accountDetails(id: 'b', changes: {'name': 'Beta', 'status': 'disabled'}),
                accountDetails(id: 'c', type: 'loan', changes: {
                  'name': 'House',
                  'classification': 'liability',
                }),
              ],
            });
          }
          if (request.method == 'PATCH') {
            return isOrderSaved
                ? jsonResponse(order(['a', 'b']))
                : refusal(422, 'validation_failed', 'No');
          }
          return jsonResponse(order(['b', 'a'], isManual: isManual));
        };

  Future<void> pump(WidgetTester tester, AccountManageServer backend) =>
      backend.pump(tester, AccountsManageScreen(service: backend.service));

  List<String> shownNames(WidgetTester tester) {
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    return ['Alpha', 'Beta', 'House']..sort((one, other) => top(one).compareTo(top(other)));
  }

  Future<void> dragFirstBelowSecond(WidgetTester tester) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.drag_handle).first),
    );
    await tester.pump(const Duration(milliseconds: 100));
    for (var step = 0; step < 5; step++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('shows all accounts in the saved order, also disabled ones', (tester) async {
    await pump(tester, backendWith());
    expect(shownNames(tester), ['Beta', 'Alpha', 'House']);
    expect(find.text('Disabled'), findsOneWidget);
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(2), reason: 'The loan is alone');
  });

  testWidgets('dragging saves the order of the type', (tester) async {
    final backend = backendWith();
    await pump(tester, backend);
    await dragFirstBelowSecond(tester);

    expect(backend.server.bodyOf(backend.writes.single), {
      'account_type': 'depository',
      'account_ids': ['a', 'b'],
    });
    expect(shownNames(tester), ['Alpha', 'Beta', 'House']);
    expect(AccountOrder.instance.compare(account('a'), account('b')), -1);
  });

  testWidgets('the first own order asks, as it changes the web too', (tester) async {
    final backend = backendWith(isManual: false);
    await pump(tester, backend);
    expect(shownNames(tester), ['Alpha', 'Beta', 'House']);

    await dragFirstBelowSecond(tester);
    expect(find.text('Use your own order?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(backend.writes, isEmpty);
    expect(shownNames(tester), ['Alpha', 'Beta', 'House']);

    await dragFirstBelowSecond(tester);
    await tester.tap(find.text('Use my order'));
    await tester.pumpAndSettle();
    expect(backend.writes, hasLength(1));

    await dragFirstBelowSecond(tester);
    expect(find.text('Use your own order?'), findsNothing);
    expect(backend.writes, hasLength(2));
  });

  testWidgets('an order that is not saved goes back', (tester) async {
    final backend = backendWith(isOrderSaved: false);
    await pump(tester, backend);
    await dragFirstBelowSecond(tester);
    expect(backend.writes, hasLength(1));
    expectErrorMessage(tester, 'The order could not be saved');
    expect(shownNames(tester), ['Beta', 'Alpha', 'House']);
  });
}
