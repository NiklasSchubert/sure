import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bulk_transaction_edit.dart';
import 'package:sure_mobile/fork/transaction_cache_prune.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/services/offline_storage_service.dart';
import 'package:sure_mobile/services/sync_service.dart';

import '../support/fake_sqflite.dart';
import '../support/taps.dart';
import '../support/transaction_edit_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
  });

  http.Response page(Map<String, Object?> transaction) => jsonResponse({
        'transactions': [transaction],
        'pagination': {'page': 1, 'per_page': 100, 'total_count': 1, 'total_pages': 1},
      });

  Object? cachedDate() => FakeSqflite.instance.transactions.single['date'];

  test('an edit made while the pages are loading survives that sync, not the next one', () async {
    final edited = Transaction.fromJson(transactionJson(date: '2026-10-31'));
    final outdatedPage = page(transactionJson());

    await http.runWithClient(
      () => SyncService().syncFromServer(accessToken: 't'),
      () => MockClient((_) async {
        rememberEdit(edited);
        await OfflineStorageService().upsertTransactionFromServer(edited);
        return outdatedPage;
      }),
    );
    expect(cachedDate(), '2026-10-31');

    await http.runWithClient(
      () => SyncService().syncFromServer(accessToken: 't'),
      () => MockClient((_) async => page(transactionJson(date: '2026-10-20'))),
    );
    expect(cachedDate(), '2026-10-20');
  });

  test('an exclusion made while the pages are loading survives that sync, not the next one',
      () async {
    final store = TransactionMetaStore.instance;
    final ordinary = transactionJson();
    final outdatedPage = page({...ordinary, 'pending': true});

    await http.runWithClient(
      () => SyncService().syncFromServer(accessToken: 't'),
      () => MockClient((_) async {
        rememberEdit(Transaction.fromJson({...ordinary, 'kind': 'one_time', 'excluded': true}));
        return outdatedPage;
      }),
    );
    expect(store.get('tx').excluded, isTrue);
    expect(store.get('tx').kind, 'one_time');
    expect(store.get('tx').pending, isTrue);
    expect(FakeSqflite.instance.transactions.single['kind'], 'one_time');

    await http.runWithClient(
      () => SyncService().syncFromServer(accessToken: 't'),
      () => MockClient((_) async => page(ordinary)),
    );
    expect(store.get('tx').excluded, isFalse);
    expect(store.get('tx').kind, 'standard');
  });

  test('a sync that fails halfway leaves no old exclusion behind', () async {
    final firstOfTwoPages = jsonResponse({
      'transactions': [transactionJson()],
      'pagination': {'page': 1, 'per_page': 100, 'total_count': 101, 'total_pages': 2},
    });
    await http.runWithClient(
      () async {
        final result = await SyncService().syncFromServer(accessToken: 't');
        expect(result.success, isFalse);
      },
      () => MockClient((request) async {
        if (request.url.queryParameters['page'] == '2') return http.Response('', 500);
        rememberEdit(Transaction.fromJson(transactionJson(kind: 'one_time', excluded: true)));
        return firstOfTwoPages;
      }),
    );

    expect(TransactionMetaStore.instance.get('tx').excluded, isTrue);
    expect(TransactionMetaStore.instance.get('tx').kind, 'one_time');
  });

  group('a sync that is overtaken', () {
    final fun = models.Category(id: 'fun', name: 'Fun');

    Future<void> syncDuring(Future<void> Function() changes) => http.runWithClient(
          () => SyncService().syncFromServer(accessToken: 't'),
          () => MockClient((_) async {
            final outdatedPage = page(transactionJson(categoryId: null));
            await changes();
            return outdatedPage;
          }),
        );

    Future<void> assign(models.Category? category) => cacheAssignedCategory(['tx'], category);

    /// As the category button of the list and the bulk edit do.
    Future<void> edit({String? name, String? categoryId}) async {
      final json = transactionJson(name: name ?? 'Bakery', categoryId: categoryId);
      await http.runWithClient(
        () async {
          final provider = TransactionsProvider()..setConnectivityService(_Online());
          final isSaved = await provider.updateTransaction(
            accessToken: 't',
            transaction: cachedTransaction(),
            name: name,
            categoryId: categoryId,
          );
          expect(isSaved, isTrue);
        },
        () => MockClient((_) async => jsonResponse(json)),
      );
    }

    Map<String, Object?> cached() => {
          for (final column in ['name', 'category_id', 'category_name'])
            column: FakeSqflite.instance.transactions.single[column],
        };

    setUp(() async {
      await syncDuring(() async {});
      expect(cached(), {'name': 'Bakery', 'category_id': null, 'category_name': null});
    });

    test('keeps an assigned category', () async {
      await syncDuring(() => assign(fun));
      expect(cached(), {'name': 'Bakery', 'category_id': 'fun', 'category_name': 'Fun'});
    });

    test('keeps an ordinary edit', () async {
      await syncDuring(() => edit(name: 'Cakes', categoryId: 'food'));
      expect(cached(), {'name': 'Cakes', 'category_id': 'food', 'category_name': 'Food'});
    });

    test('keeps the edit made after an assignment', () async {
      await syncDuring(() async {
        await assign(fun);
        await edit(name: 'Cakes', categoryId: 'food');
      });
      expect(cached(), {'name': 'Cakes', 'category_id': 'food', 'category_name': 'Food'});
    });

    test('keeps the category assigned after an edit, and the rest of the edit', () async {
      await syncDuring(() async {
        await edit(name: 'Cakes', categoryId: 'food');
        await assign(fun);
      });
      expect(cached(), {'name': 'Cakes', 'category_id': 'fun', 'category_name': 'Fun'});
    });

    test('keeps a category that was taken away again', () async {
      await syncDuring(() async {
        await edit(name: 'Cakes', categoryId: 'food');
        await assign(null);
      });
      expect(cached(), {'name': 'Cakes', 'category_id': null, 'category_name': null});
    });

    test('keeps the category assigned to the survivor of a merge', () async {
      await syncDuring(() async {
        final booked = Transaction.fromJson(transactionJson(name: 'Booked'));
        rememberMerge(removedId: 'hold', survivor: booked);
        await assign(fun);
      });
      expect(cached(), {'name': 'Booked', 'category_id': 'fun', 'category_name': 'Fun'});
    });

    test('leaves the next one to the server', () async {
      await edit(name: 'Cakes', categoryId: 'food');
      await assign(fun);
      await syncDuring(() async {});
      expect(cached(), {'name': 'Bakery', 'category_id': null, 'category_name': null});
    });
  });

  testWidgets('a bulk edit during a sync survives it', (tester) async {
    Map<String, Object?> json(String id, {String? categoryId}) =>
        {...transactionJson(categoryId: categoryId), 'id': id};
    http.Response pageOfBoth() => jsonResponse({
          'transactions': [json('a'), json('b')],
          'pagination': {'page': 1, 'per_page': 100, 'total_count': 2, 'total_pages': 1},
        });
    List<Object?> cachedCategories() =>
        [for (final row in FakeSqflite.instance.transactions) row['category_id']];

    final answer = Completer<http.Response>();
    final client = MockClient((request) async {
      if (request.method == 'GET') return answer.future;
      return jsonResponse(json(request.url.pathSegments.last, categoryId: 'food'));
    });
    late TransactionsProvider provider;
    late Future<SyncResult> syncing;
    http.runWithClient(() {
      provider = TransactionsProvider()..setConnectivityService(_Online());
      syncing = SyncService().syncFromServer(accessToken: 't');
    }, () => client);
    final transactions = [
      for (final id in ['a', 'b'])
        OfflineTransaction.fromTransaction(Transaction.fromJson(json(id)), localId: 'local-$id'),
    ];

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _SignedIn()),
          ChangeNotifierProvider<TransactionsProvider>.value(value: provider),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => setCategoryOnTransactions(
                  context,
                  transactions: transactions,
                  categories: [models.Category(id: 'food', name: 'Food')],
                ),
                child: const Text('Start'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await tapControl(tester, find.text('Food'));
    await tester.pumpAndSettle();
    expect(cachedCategories(), ['food', 'food']);

    answer.complete(pageOfBoth());
    await tester.pumpAndSettle();
    expect((await syncing).syncedCount, 2);
    expect(cachedCategories(), ['food', 'food']);
  });
}

class _Online extends ChangeNotifier implements ConnectivityService {
  @override
  bool get isOnline => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SignedIn extends ChangeNotifier implements AuthProvider {
  @override
  Future<String?> getValidAccessToken() async => 't';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
