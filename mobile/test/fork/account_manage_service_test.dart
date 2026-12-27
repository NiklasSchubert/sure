import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/account_manage_service.dart';
import 'package:sure_mobile/fork/account_recalculation.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/phone_files.dart';

import 'support/account_entries_harness.dart' show jsonResponse;
import 'support/managed_account_fixtures.dart';

void main() {
  final requests = <http.Request>[];
  Object? answer;
  var status = 200;

  setUp(() {
    requests.clear();
    answer = accountDetails();
    status = 200;
  });

  final service = AccountManageService(
    client: MockClient((request) async {
      requests.add(request);
      return jsonResponse(answer, status);
    }),
  );

  final writes = <(String, Future<Object?> Function(), String, Object?)>[
    (
      'creates',
      () => service.create(accessToken: 't', fields: const {'name': 'New'}),
      'POST /api/v1/accounts',
      {
        'account': {'name': 'New'},
      },
    ),
    (
      'changes',
      () => service.update(accessToken: 't', id: 'acc', changes: const {'notes': 'IBAN'}),
      'PATCH /api/v1/accounts/acc',
      {
        'account': {'notes': 'IBAN'},
      },
    ),
    ('deletes', () async {
      await service.delete(accessToken: 't', id: 'a/b');
      return null;
    }, 'DELETE /api/v1/accounts/a%2Fb', null),
    for (final action in AccountAction.values)
      (
        action.name,
        () => service.run(action, accessToken: 't', id: 'acc'),
        'POST /api/v1/accounts/acc/${action.path}',
        null,
      ),
    (
      'reconciles',
      () => service.reconcileAll(accessToken: 't', id: 'acc', status: 'cleared'),
      'POST /api/v1/accounts/acc/reconcile_all',
      {'reconciled_status': 'cleared'},
    ),
    (
      'shares',
      () => service.share(
            accessToken: 't',
            id: 'acc',
            permissions: const {'ann': 'read_only', 'ben': null},
          ),
      'PATCH /api/v1/accounts/acc/sharing',
      {
        'members': [
          {'user_id': 'ann', 'shared': true, 'permission': 'read_only'},
          {'user_id': 'ben', 'shared': false},
        ],
      },
    ),
    (
      'includes in finances',
      () => service.includeInFinances(accessToken: 't', id: 'acc', isIncluded: false),
      'PATCH /api/v1/accounts/acc/sharing/finance_inclusion',
      {'include_in_finances': false},
    ),
    (
      'chooses a logo',
      () => service.chooseLogo(accessToken: 't', id: 'acc', choice: 'google'),
      'POST /api/v1/accounts/acc/logo',
      {'choice': 'google'},
    ),
    (
      'removes the logo',
      () => service.removeLogo(accessToken: 't', id: 'acc'),
      'DELETE /api/v1/accounts/acc/logo',
      null,
    ),
    (
      'saves the order',
      () => service.saveOrder(accessToken: 't', accountType: 'loan', accountIds: const ['b', 'a']),
      'PATCH /api/v1/account_order',
      {
        'account_type': 'loan',
        'account_ids': ['b', 'a'],
      },
    ),
  ];

  for (final (name, write, endpoint, body) in writes) {
    test('$name with one request', () async {
      await write();

      final request = requests.single;
      expect('${request.method} ${request.url.path}', endpoint);
      expect(request.body.isEmpty ? null : jsonDecode(request.body), body);
    });

    test('$name: a lost answer is unconfirmed, a refusal is not', () async {
      status = 500;
      await expectLater(write(), throwsA(isA<UnconfirmedWriteException>()));

      status = 422;
      answer = {'error': 'validation_failed', 'message': 'No'};
      await expectLater(
        write(),
        throwsA(isA<ForkApiException>().having((e) => e.message, 'message', 'No')),
      );
    });
  }

  test('a deletion the server says has failed is a refusal', () async {
    status = 503;
    answer = {'error': 'deletion_failed', 'message': 'Try again later'};
    await expectLater(
      service.delete(accessToken: 't', id: 'acc'),
      throwsA(isA<ForkApiException>()),
    );
  });

  test('lists disabled accounts too, but none that is being deleted', () async {
    answer = {
      'accounts': [
        for (final status in ['active', 'draft', 'disabled', 'pending_deletion'])
          accountDetails(id: status, changes: {'status': status}),
      ],
    };

    final accounts = await service.fetchAll(accessToken: 't');

    expect(accounts.map((account) => account.id), ['active', 'draft', 'disabled']);
    expect(requests.single.url.queryParameters['include_disabled'], 'true');
  });

  test('reads the order of all types', () async {
    answer = {
      'manual': true,
      'account_ids': {
        'loan': ['b', 'a'],
        'depository': ['c'],
      },
    };

    final order = await service.fetchOrder(accessToken: 't');

    expect(order.isManual, isTrue);
    expect(order.accountIds, ['b', 'a', 'c']);
  });

  test('uploads an image with its type', () async {
    final directory = await Directory.systemTemp.createTemp('account_logo');
    addTearDown(() => directory.delete(recursive: true));
    final file = await File('${directory.path}/picked').writeAsBytes([1, 2, 3]);
    final picked = PickedFile(file: file, name: 'Bank.PNG', size: 3);

    await service.uploadLogo(accessToken: 't', id: 'acc', picked: picked);

    final request = requests.single;
    expect('${request.method} ${request.url.path}', 'POST /api/v1/accounts/acc/logo');
    expect(request.body, contains('name="file"; filename="Bank.PNG"'));
    expect(request.body, contains('content-type: image/png'));
  });
}
