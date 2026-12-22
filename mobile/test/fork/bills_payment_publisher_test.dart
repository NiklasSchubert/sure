import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/bills_payment_publisher.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';

import '../support/category_fakes.dart';

/// Every sync runs until the test finishes it.
class _SlowTransactionsProvider extends FakeTransactionsProvider {
  final List<(String, Completer<void>)> syncs = [];

  _SlowTransactionsProvider() : super([]);

  @override
  Future<void> fetchTransactions({
    required String accessToken,
    String? accountId,
    bool forceSync = false,
  }) {
    super.fetchTransactions(accessToken: accessToken, accountId: accountId, forceSync: forceSync);
    final sync = Completer<void>();
    syncs.add((accessToken, sync));
    return sync.future;
  }

  List<String> get tokens => [for (final (token, _) in syncs) token];

  Future<void> finishLast() async {
    syncs.last.$2.complete();
    await pumpEventQueue();
  }
}

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  bool get isAuthenticated => true;

  @override
  Null get user => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _SlowTransactionsProvider transactions;
  late LinkedPaymentPublisher publisher;
  late int budgetReloads;
  String? signedInUser;

  setUp(() {
    transactions = _SlowTransactionsProvider();
    signedInUser = 'anna';
    publisher = LinkedPaymentPublisher(transactions: transactions, signedInUser: () => signedInUser);
    budgetReloads = 0;
    void countReload() => budgetReloads++;
    categoryRevision.addListener(countReload);
    addTearDown(() => categoryRevision.removeListener(countReload));
  });

  test('a payment syncs the transactions and reloads the budgets at once', () {
    publisher.publish('t1');

    expect(transactions.calls, ['sync transactions']);
    expect(budgetReloads, 1);
  });

  test('payments linked during a sync share one more, with the newest token', () async {
    for (final token in ['t1', 't2', 't3', 't4']) {
      unawaited(publisher.publish(token));
    }
    expect(transactions.tokens, ['t1']);

    await transactions.finishLast();
    expect(transactions.tokens, ['t1', 't4']);
    expect(budgetReloads, 2);

    await transactions.finishLast();
    expect(transactions.tokens, ['t1', 't4']);

    unawaited(publisher.publish('t5'));
    expect(transactions.tokens, ['t1', 't4', 't5']);
    expect(budgetReloads, 3);
  });

  for (final (event, userAfterwards) in [('signing out', null), ('a change of user', 'ben')]) {
    test('$event drops the sync that waits', () async {
      unawaited(publisher.publish('t1'));
      unawaited(publisher.publish('t2'));

      signedInUser = userAfterwards;
      await transactions.finishLast();
      expect(transactions.tokens, ['t1']);
      expect(budgetReloads, 1);

      signedInUser = 'ben';
      unawaited(publisher.publish('t3'));
      expect(transactions.tokens, ['t1', 't3']);
    });
  }

  testWidgets('screens opened one after the other share their syncs', (tester) async {
    Future<LinkedPaymentPublisher> openScreen() async {
      late LinkedPaymentPublisher ofScreen;
      await tester.pumpWidget(
        MultiProvider(
          key: UniqueKey(),
          providers: [
            ChangeNotifierProvider<TransactionsProvider>.value(value: transactions),
            ChangeNotifierProvider<AuthProvider>(create: (_) => _FakeAuthProvider()),
          ],
          child: Builder(
            builder: (context) {
              ofScreen = LinkedPaymentPublisher.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
      return ofScreen;
    }

    final first = await openScreen();
    unawaited(first.publish('t1'));
    final second = await openScreen();
    unawaited(second.publish('t2'));

    expect(transactions.tokens, ['t1']);
  });
}
