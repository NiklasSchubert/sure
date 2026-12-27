import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/account_manage_screen.dart';
import 'package:sure_mobile/fork/transaction_cache_prune.dart';

import '../support/fake_sqflite.dart';
import '../support/messages.dart';
import 'support/account_entries_harness.dart';
import 'support/fake_phone_files.dart';
import 'support/managed_account_fixtures.dart';

void main() {
  Future<void> pump(WidgetTester tester, AccountManageServer backend, {FakePhoneFiles? files}) =>
      backend.pump(
        tester,
        AccountManageScreen(
          accountId: 'acc',
          service: backend.service,
          files: files ?? FakePhoneFiles(),
        ),
      );

  Future<void> tapRow(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  const nothing = {
    'edit': false,
    'delete': false,
    'unlink': false,
    'set_default': false,
    'reconcile': false,
  };
  const everyAction = [
    'Edit account',
    'Icon',
    'Sharing',
    'Set as default',
    'Exclude from all reports',
    'Disable account',
    'Mark all as reconciled',
    'Unlink from provider',
    'Delete account',
  ];
  final cases = <(String, Map<String, bool>, Set<String>)>[
    (
      'the owner of a manual account',
      allAbilities,
      {
        'Edit account',
        'Icon',
        'Sharing',
        'Set as default',
        'Exclude from all reports',
        'Disable account',
        'Mark all as reconciled',
        'Delete account',
      },
    ),
    (
      'someone with full control',
      {...nothing, 'edit': true},
      {'Edit account', 'Icon', 'Sharing', 'Exclude from all reports', 'Disable account'},
    ),
    ('someone who may only look', nothing, {'Sharing'}),
    (
      'an admin with a linked account',
      {...nothing, 'edit': true, 'unlink': true},
      {
        'Edit account',
        'Icon',
        'Sharing',
        'Exclude from all reports',
        'Disable account',
        'Unlink from provider',
      },
    ),
  ];
  for (final (who, abilities, offered) in cases) {
    testWidgets('$who is offered what the server allows', (tester) async {
      await pump(tester, AccountManageServer(accountDetails(abilities: abilities)));
      for (final action in everyAction) {
        expect(
          find.text(action),
          offered.contains(action) ? findsOneWidget : findsNothing,
          reason: action,
        );
      }
    });
  }

  testWidgets('a property has no icon', (tester) async {
    await pump(tester, AccountManageServer(accountDetails(type: 'property')));
    expect(find.text('Edit account'), findsOneWidget);
    expect(find.text('Icon'), findsNothing);
  });

  const actions = <(String, Map<String, dynamic>, String)>[
    ('Set as default', {}, 'set_default'),
    ('Remove as default', {'is_default': true}, 'remove_default'),
    ('Disable account', {}, 'disable'),
    ('Enable account', {'status': 'disabled'}, 'enable'),
  ];
  for (final (label, changes, path) in actions) {
    testWidgets('$label asks the server and refreshes the app', (tester) async {
      final backend = AccountManageServer(accountDetails(changes: changes));
      await pump(tester, backend);
      await tapRow(tester, label);
      expect(backend.writes.single.url.path, '$accountPath/$path');
      expectPlainMessage(tester, 'Account updated');
      expect(backend.server.accounts.loads, 1);
    });
  }

  testWidgets('the reports switch says what it does next', (tester) async {
    final backend = AccountManageServer();
    await pump(tester, backend);
    backend.details = accountDetails(changes: {'exclude_from_reports': true});
    await tapRow(tester, 'Exclude from all reports');
    expect(backend.sentAccount, {'exclude_from_reports': true});
    expect(find.text('Not in reports'), findsOneWidget);
    expect(find.text('Include in reports'), findsOneWidget);
  });

  for (final (label, method) in [('Disable account', 'POST'), ('Exclude from all reports', 'PATCH')]) {
    testWidgets('$label goes on when the user leaves at once', (tester) async {
      final backend = AccountManageServer();
      final navigator = GlobalKey<NavigatorState>();
      await backend.pump(
        tester,
        Navigator(
          key: navigator,
          onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        ),
      );
      unawaited(navigator.currentState?.push(MaterialPageRoute<void>(
        builder: (_) => AccountManageScreen(accountId: 'acc', service: backend.service),
      )));
      await tester.pumpAndSettle();

      final renewal = Completer<void>();
      backend.server.auth.renewal = renewal.future;
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      navigator.currentState?.pop();
      await tester.pumpAndSettle();
      renewal.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(backend.writes.single.method, method);
      expectPlainMessage(tester, 'Account updated');
    });
  }

  testWidgets('unlinks only after a confirmation', (tester) async {
    final backend = AccountManageServer(accountDetails(abilities: {'unlink': true}));
    await pump(tester, backend);
    await tapRow(tester, 'Unlink from provider');
    await tapRow(tester, 'Cancel');
    expect(backend.writes, isEmpty);

    await tapRow(tester, 'Unlink from provider');
    await tapRow(tester, 'Unlink');
    expect(backend.writes.single.url.path, '$accountPath/unlink');
  });

  testWidgets('marks all transactions only after a confirmation', (tester) async {
    final backend = AccountManageServer()
      ..override = (request) =>
          request.url.path.endsWith('/reconcile_all') ? jsonResponse({'updated': 3}) : null;
    await pump(tester, backend);
    await tapRow(tester, 'Mark all as cleared');
    expect(backend.writes, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Mark all as cleared'));
    await tester.pumpAndSettle();
    expect(backend.server.bodyOf(backend.writes.single), {'reconciled_status': 'cleared'});
    expectPlainMessage(tester, '3 transactions changed');
  });

  group('deleting', () {
    Map<String, Object?> row(String localId, String? serverId, String accountId) => {
          'local_id': localId,
          'server_id': serverId,
          'account_id': accountId,
          'name': localId,
          'date': '2026-01-01',
          'amount': '1.00',
          'currency': 'EUR',
          'nature': 'expense',
          'sync_status': serverId == null ? 'pending' : 'synced',
          'created_at': '2026-01-01T00:00:00.000',
          'updated_at': '2026-01-01T00:00:00.000',
        };

    testWidgets('takes the transactions off the phone, also unsent ones', (tester) async {
      final backend = AccountManageServer();
      await pump(tester, backend);
      FakeSqflite.instance.transactions = [
        row('sent', 'server-1', 'acc'),
        row('unsent', null, 'acc'),
        row('other', 'server-2', 'other'),
      ];

      await tapRow(tester, 'Delete account');
      expect(find.text('Delete "Depot"?'), findsOneWidget);
      expect(backend.writes, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
      await tester.pumpAndSettle();

      expect('${backend.writes.single.method} ${backend.writes.single.url.path}',
          'DELETE $accountPath');
      expect(FakeSqflite.instance.transactions.map((row) => row['local_id']), ['other']);
      expect(wasRemovedHere('server-1'), isTrue);
      expect(wasRemovedHere('server-2'), isFalse);
      expect(backend.server.accounts.loads, 1);
      expect(backend.server.transactionCalls, isNotEmpty);
    });

    testWidgets('keeps everything when the server refuses', (tester) async {
      final backend = AccountManageServer()
        ..override = (request) => request.method == 'DELETE'
            ? refusal(422, 'validation_failed', 'Cannot delete a linked account')
            : null;
      await pump(tester, backend);
      FakeSqflite.instance.transactions = [row('sent', 'server-1', 'acc')];
      await tapRow(tester, 'Delete account');
      await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
      await tester.pumpAndSettle();
      expectErrorMessage(tester, 'Cannot delete a linked account');
      expect(FakeSqflite.instance.transactions, hasLength(1));
      expect(find.text('Edit account'), findsOneWidget);
    });
  });

  testWidgets('says so when the account or the endpoint is missing', (tester) async {
    final gone = AccountManageServer()..override = (_) => refusal(404, 'not_found');
    await pump(tester, gone);
    expect(find.text('This account no longer exists'), findsOneWidget);

    final old = AccountManageServer()..override = (_) => missingRoute();
    await tester.pumpWidget(const SizedBox());
    await pump(tester, old);
    expect(find.text("Your server can't do this yet. Update it first."), findsOneWidget);
  });

  group('icon', () {
    const pixel =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

    AccountManageServer backendWith(List<Map<String, Object?>> candidates, {bool removable = false}) =>
        AccountManageServer(accountDetails(changes: {
          'logo': {'url': null, 'removable': removable},
        }))
          ..override = (request) => request.url.path.endsWith('/candidates')
              ? jsonResponse({'candidates': candidates})
              : null;

    testWidgets('is chosen from what was found', (tester) async {
      final backend = backendWith([
        {'choice': 'google-1', 'label': 'Google', 'image': pixel, 'current': false},
      ]);
      await pump(tester, backend);
      await tapRow(tester, 'Icon');
      expect(find.text('Remove icon'), findsNothing);
      await tapRow(tester, 'Google');
      expect(backend.server.bodyOf(backend.writes.single), {'choice': 'google-1'});
      expect(find.text('Edit account'), findsOneWidget);
    });

    testWidgets('is still uploaded when the user leaves at once', (tester) async {
      final backend = backendWith(const []);
      final files = FakePhoneFiles(picked: pickedFile('statement.pdf'));
      await pump(tester, backend, files: files);
      await tapRow(tester, 'Icon');
      final renewal = Completer<void>();
      backend.server.auth.renewal = renewal.future;
      await tester.tap(find.text('Upload your own image'));
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      renewal.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(files.calls, ['pick up to 1048576', 'delete /cache/picked']);
      expectErrorMessage(tester, 'Choose a PNG, JPEG, GIF, WebP or ICO image');
    });

    testWidgets('can be removed', (tester) async {
      final backend = backendWith(const [], removable: true);
      await pump(tester, backend);
      await tapRow(tester, 'Icon');
      expect(find.textContaining('No icons were found'), findsOneWidget);
      await tapRow(tester, 'Remove icon');
      expect('${backend.writes.single.method} ${backend.writes.single.url.path}',
          'DELETE $accountPath/logo');
    });

    testWidgets('must be an image', (tester) async {
      final backend = backendWith(const []);
      final files = FakePhoneFiles(picked: pickedFile('statement.pdf'));
      await pump(tester, backend, files: files);
      await tapRow(tester, 'Icon');
      await tapRow(tester, 'Upload your own image');
      expectErrorMessage(tester, 'Choose a PNG, JPEG, GIF, WebP or ICO image');
      expect(files.calls, ['pick up to 1048576', 'delete /cache/picked']);
      expect(backend.writes, isEmpty);
    });
  });
}
