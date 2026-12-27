import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/account_sharing_screen.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';

import 'support/account_entries_harness.dart';
import 'support/managed_account_fixtures.dart';

const _permissions = ['full_control', 'read_write', 'read_only'];

Map<String, dynamic> _sharing({
  bool canManage = true,
  List<Map<String, Object?>> members = const [],
  bool? isInFinances,
}) =>
    {
      'owner_name': 'Ann',
      'can_manage': canManage,
      'permission': canManage ? 'owner' : 'read_only',
      'include_in_finances': isInFinances,
      'permissions': _permissions,
      'members': members,
    };

void main() {
  Future<AccountManageServer> pump(WidgetTester tester, Map<String, dynamic> sharing) async {
    final backend = AccountManageServer()..override = (_) => jsonResponse(sharing);
    await backend.pump(
      tester,
      AccountSharingScreen(accountId: 'acc', service: backend.service),
    );
    return backend;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('the owner shares with some and takes it from others', (tester) async {
    final backend = await pump(
      tester,
      _sharing(members: [
        {'user_id': 'ben', 'name': 'Ben', 'shared': false, 'permission': null},
        {'user_id': 'cleo', 'name': 'Cleo', 'shared': true, 'permission': 'read_only'},
        {'user_id': 'dan', 'name': 'Dan', 'shared': true, 'permission': 'full_control'},
      ]),
    );

    Future<void> choose(String member, String permission) async {
      await tester.tap(find.byWidgetPredicate(
        (widget) => widget is RecurringSelect && widget.label == member,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text(permission).last);
      await tester.pumpAndSettle();
    }

    await choose('Ben', 'Can annotate');
    await choose('Cleo', 'Not shared');
    await save(tester);

    final request = backend.writes.single;
    expect(request.url.path, '$accountPath/sharing');
    expect(backend.server.bodyOf(request), {
      'members': [
        {'user_id': 'ben', 'shared': true, 'permission': 'read_write'},
        {'user_id': 'cleo', 'shared': false},
      ],
    });
    expect(backend.server.accounts.loads, 1);
  });

  testWidgets('someone it is shared with only decides about their own finances', (tester) async {
    final backend = await pump(tester, _sharing(canManage: false, isInFinances: true));
    expect(find.text('Owner: Ann'), findsOneWidget);
    expect(find.text('View only'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await save(tester);

    final request = backend.writes.single;
    expect(request.url.path, '$accountPath/sharing/finance_inclusion');
    expect(backend.server.bodyOf(request), {'include_in_finances': false});
    expect(backend.server.accounts.loads, 1);
  });

  testWidgets('an owner without a household has nothing to save', (tester) async {
    await pump(tester, _sharing());
    expect(find.text('There is nobody else in your household to share with'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Save'), findsNothing);
  });
}
