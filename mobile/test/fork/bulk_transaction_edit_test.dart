import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/bulk_transaction_edit.dart';
import 'package:sure_mobile/fork/fork_strings.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  Future<String?> getValidAccessToken() async => 'token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _RecordedUpdate = ({String id, String? categoryId, bool clearCategory, List<String>? tagIds});

class _RecordingTransactionsProvider extends TransactionsProvider {
  final List<_RecordedUpdate> updates = [];
  Set<String> failingIds = {};

  @override
  Future<bool> updateTransaction({
    required String accessToken,
    required OfflineTransaction transaction,
    String? name,
    String? notes,
    String? categoryId,
    bool clearCategory = false,
    String? merchantId,
    bool clearMerchant = false,
    List<String>? tagIds,
  }) async {
    final id = transaction.id!;
    updates.add((id: id, categoryId: categoryId, clearCategory: clearCategory, tagIds: tagIds));
    return !failingIds.contains(id);
  }
}

OfflineTransaction _transaction(
  String id, {
  List<String> tagIds = const [],
  bool? splitChild,
}) {
  return OfflineTransaction(
    id: id,
    localId: 'local-$id',
    accountId: 'checking',
    name: 'Shop $id',
    date: '2026-11-15',
    amount: '€10.00',
    currency: 'EUR',
    nature: 'expense',
    tagIds: tagIds,
    splitChild: splitChild,
    syncStatus: SyncStatus.synced,
  );
}

void main() {
  late _RecordingTransactionsProvider transactions;
  late bool? changed;

  Future<void> pumpAndStart(
    WidgetTester tester,
    Future<bool> Function(BuildContext context) start,
  ) async {
    transactions = _RecordingTransactionsProvider();
    changed = null;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: _FakeAuthProvider()),
          ChangeNotifierProvider<TransactionsProvider>.value(value: transactions),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => changed = await start(context),
                child: const Text('start'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
  }

  group('setCategoryOnTransactions', () {
    final food = models.Category(id: 'food', name: 'Food');

    setUp(() {
      TransactionMetaStore.instance.record({
        'id': 'transfer',
        'kind': 'funds_movement',
        'transfer': {'id': 'transfer-1'},
      });
    });

    testWidgets('sets the picked category on all but transfers and split parts',
        (tester) async {
      await pumpAndStart(
        tester,
        (context) => setCategoryOnTransactions(
          context,
          transactions: [
            _transaction('a'),
            _transaction('transfer'),
            _transaction('part', splitChild: true),
            _transaction('b'),
          ],
          categories: [food],
        ),
      );
      transactions.failingIds = {'b'};

      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();

      expect(transactions.updates, [
        (id: 'a', categoryId: 'food', clearCategory: false, tagIds: null),
        (id: 'b', categoryId: 'food', clearCategory: false, tagIds: null),
      ]);
      expect(find.text('Updated 1 transaction, 1 failed, 2 skipped'), findsOneWidget);
      expect(changed, isTrue);
    });

    testWidgets('clears the category when Uncategorized is picked', (tester) async {
      await pumpAndStart(
        tester,
        (context) => setCategoryOnTransactions(
          context,
          transactions: [_transaction('a')],
          categories: [food],
        ),
      );

      await tester.tap(find.text(ForkStrings.uncategorized));
      await tester.pumpAndSettle();

      expect(transactions.updates, [
        (id: 'a', categoryId: null, clearCategory: true, tagIds: null),
      ]);
    });
  });

  group('setTagsOnTransactions', () {
    const tagNamesById = {'t1': 'Holiday', 't2': 'Work'};

    testWidgets('adding to the shared tags asks nothing', (tester) async {
      await pumpAndStart(
        tester,
        (context) => setTagsOnTransactions(
          context,
          transactions: [
            _transaction('a', tagIds: ['t1']),
            _transaction('b', tagIds: ['t1']),
          ],
          tagNamesById: tagNamesById,
        ),
      );

      await tester.tap(find.text('Work'));
      await tester.tap(find.text(ForkStrings.apply));
      await tester.pumpAndSettle();

      expect(find.text(ForkStrings.overwriteTagsTitle), findsNothing);
      expect(transactions.updates.map((u) => [u.id, u.tagIds]), [
        ['a', ['t1', 't2']],
        ['b', ['t1', 't2']],
      ]);
    });

    testWidgets('warns before removing a tag and applies once confirmed',
        (tester) async {
      await pumpAndStart(
        tester,
        (context) => setTagsOnTransactions(
          context,
          transactions: [
            _transaction('a', tagIds: ['t1']),
            _transaction('b', tagIds: ['t2']),
          ],
          tagNamesById: tagNamesById,
        ),
      );

      await tester.tap(find.text('Work'));
      await tester.tap(find.text(ForkStrings.apply));
      await tester.pumpAndSettle();

      expect(
        find.text('Applying this action would overwrite tags in the transaction Shop a'),
        findsOneWidget,
      );
      expect(transactions.updates, isEmpty);

      await tester.tap(find.widgetWithText(TextButton, ForkStrings.apply));
      await tester.pumpAndSettle();

      expect(transactions.updates.map((u) => [u.id, u.tagIds]), [
        ['a', ['t2']],
        ['b', ['t2']],
      ]);
    });

    testWidgets('cancelling the warning changes nothing', (tester) async {
      await pumpAndStart(
        tester,
        (context) => setTagsOnTransactions(
          context,
          transactions: [_transaction('a', tagIds: ['t1'])],
          tagNamesById: tagNamesById,
        ),
      );

      await tester.tap(find.text('Holiday'));
      await tester.tap(find.text(ForkStrings.apply));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(transactions.updates, isEmpty);
      expect(changed, isFalse);
    });
  });

  test('transactionsLosingTags lists only those with a tag outside the set', () {
    final keeps = _transaction('keeps', tagIds: ['t1']);
    final loses = _transaction('loses', tagIds: ['t1', 't3']);
    final untagged = _transaction('untagged');

    expect(transactionsLosingTags([keeps, loses, untagged], {'t1', 't2'}), [loses]);
  });

  test('the overwrite warning names two transactions and counts the rest', () {
    expect(
      ForkStrings.tagOverwriteWarning(['Rent', 'Gym', 'Bakery', 'Fuel']),
      'Applying this action would overwrite tags in the transactions Rent, Gym and 2 more',
    );
    expect(
      ForkStrings.tagOverwriteWarning(['Rent', 'Gym']),
      'Applying this action would overwrite tags in the transactions Rent, Gym',
    );
  });
}
