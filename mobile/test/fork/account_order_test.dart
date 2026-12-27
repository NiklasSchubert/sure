import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_order.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';

import 'support/transfer_fixtures.dart' show account;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('puts accounts without a place last and leaves two of them open', () async {
    final order = AccountOrder();
    await order.replace((isManual: true, accountIds: ['b', 'a']));
    expect(order.compare(account('a'), account('b')), 1);
    expect(order.compare(account('new'), account('a')), 1);
    expect(order.compare(account('a'), account('new')), -1);
    expect(order.compare(account('new'), account('newer')), isNull);
  });

  test('ignores an order the user switched off', () async {
    final order = AccountOrder();
    await order.replace((isManual: false, accountIds: ['b', 'a']));
    expect(order.compare(account('a'), account('b')), isNull);
  });

  test('is still known without a connection', () async {
    await AccountOrder().replace((isManual: true, accountIds: ['b', 'a']));
    final restarted = AccountOrder();
    await restarted.load();
    await restarted.refresh(() async => throw const ForkApiException(null));
    expect(restarted.compare(account('a'), account('b')), 1);
  });

  test('an answer older than a change does not undo it', () async {
    final order = AccountOrder();
    await order.refresh(() async {
      await order.replace((isManual: true, accountIds: ['a', 'b']));
      return (isManual: true, accountIds: ['b', 'a']);
    });
    expect(order.compare(account('a'), account('b')), -1);
  });
}
