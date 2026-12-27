import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_change_publisher.dart';
import 'package:sure_mobile/fork/account_recalculation.dart';
import 'package:sure_mobile/fork/bank_sync_scope.dart';
import 'package:sure_mobile/fork/bills_payment_publisher.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/managed_merchant.dart';
import 'package:sure_mobile/fork/merchant_change_publisher.dart';
import 'package:sure_mobile/fork/pending_duplicate_publisher.dart';
import 'package:sure_mobile/fork/phone_files.dart';
import 'package:sure_mobile/fork/quick_categorize_publisher.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/tag_change_publisher.dart';
import 'package:sure_mobile/fork/transaction_edit_publisher.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/fork/transfer_publisher.dart';
import 'package:sure_mobile/fork/transfer_service.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/models/transaction_tag.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/merchants_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/services/sync_service.dart';

import '../support/fake_sqflite.dart';
import '../support/transaction_edit_fixtures.dart';
import 'support/transfer_fixtures.dart' hide transactionJson;

/// Anna's server. The user changes to Ben while it answers [changesUserAt].
class _Server {
  final String changesUserAt;
  final paths = <String>[];

  /// Anna's requests after Ben has signed in.
  final latePaths = <String>[];
  bool _isBen = false;

  _Server({required this.changesUserAt});

  late final client = MockClient((request) async {
    final path = '${request.method} ${request.url.path}';
    paths.add(path);
    if (_isBen) latePaths.add(path);
    if (!_isBen && path == changesUserAt) {
      _isBen = true;
      await Session.end();
      _signIn('ben');
      await _untilReady();
    }
    return switch (request.url.path) {
      '/api/v1/transactions' when request.method == 'POST' => jsonResponse(transactionJson(), 201),
      '/api/v1/transactions' => jsonResponse({
          'transactions': [
            {...transactionJson(), 'excluded': true},
          ],
          'pagination': {'page': 1, 'per_page': 100, 'total_count': 1, 'total_pages': 1},
        }),
      '/api/v1/accounts' => jsonResponse({
          'accounts': [
            {
              'id': 'annas',
              'name': 'Giro',
              'balance': '€1.00',
              'currency': 'EUR',
              'classification': 'asset',
              'account_type': 'depository',
            },
          ],
          'pagination': {'page': 1, 'per_page': 100, 'total_count': 1, 'total_pages': 1},
        }),
      _ => jsonResponse(<String, Object>{}),
    };
  });
}

void _signIn(String apiKey) =>
    Session.follow(user: null, tokens: null, apiKey: apiKey, isResumed: false);

Future<void> _untilReady() async {
  while (!Session.current.isReady) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    for (final channel in [PhoneFiles.channel, const MethodChannel('home_widget')]) {
      messenger.setMockMethodCallHandler(channel, (_) async => null);
    }
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    Session.reset();
    _signIn('anna');
    await _untilReady();
  });

  void expectNothingOfAnna(_Server server) {
    expect(server.latePaths, isEmpty);
    expect(FakeSqflite.instance.transactions, isEmpty);
    expect(FakeSqflite.instance.accounts, isEmpty);
    expect(TransactionMetaStore.instance.get('tx').excluded, isFalse);
  }

  for (final (step, path) in [
    ('uploading', 'POST /api/v1/transactions'),
    ('downloading', 'GET /api/v1/transactions'),
    ('loading the accounts', 'GET /api/v1/accounts'),
  ]) {
    test('a full sync stops when the user changes while $step', () async {
      final server = _Server(changesUserAt: path);
      if (step == 'uploading') {
        FakeSqflite.instance.transactions = [
          {
            ...cachedTransaction().toDatabaseMap(),
            'server_id': null,
            'account_id': 'annas',
            'sync_status': 'pending',
          },
        ];
      }

      await http.runWithClient(
        () async {
          final sync = SyncService();
          final result = await sync.performFullSync('anna');
          expect(result.success, isFalse);
          expect(sync.isSyncing, isFalse);
        },
        () => server.client,
      );

      expect(server.paths, contains(path));
      expect(server.latePaths, isEmpty);
      expect(FakeSqflite.instance.accounts, isEmpty);
      expect(
        FakeSqflite.instance.transactions.where((row) => row['sync_status'] == 'synced'),
        isEmpty,
      );
    });
  }

  test('an upload answered after the user changed downloads nothing', () async {
    final server = _Server(changesUserAt: 'POST /api/v1/transactions');
    await http.runWithClient(
      () async {
        final provider = TransactionsProvider()..setConnectivityService(FakeConnectivity());
        await provider.createTransaction(
          accessToken: 'anna',
          accountId: 'annas',
          name: 'Bread',
          date: '2026-11-15',
          amount: '1',
          currency: 'EUR',
          nature: 'expense',
        );
        await pumpEventQueue(times: 100);
      },
      () => server.client,
    );

    expect(server.paths, contains('POST /api/v1/transactions'));
    expect(server.latePaths, isEmpty);
    expect(TransactionMetaStore.instance.get('tx').excluded, isFalse);
  });

  test('accounts answered after the user changed are not kept', () async {
    final server = _Server(changesUserAt: 'GET /api/v1/accounts');
    await http.runWithClient(
      () async {
        final provider = AccountsProvider()..setConnectivityService(FakeConnectivity());
        expect(await provider.fetchAccounts(accessToken: 'anna', forceSync: true), isFalse);
        expect(provider.accounts, isEmpty);
        expect(provider.isLoading, isFalse);
      },
      () => server.client,
    );

    expectNothingOfAnna(server);
  });

  testWidgets('a bank sync loads no accounts once the user changed', (tester) async {
    final transactions = _OvertakenTransactions();
    final accounts = _CountingAccounts();
    await http.runWithClient(
      () => tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: FakeAuthProvider()),
            ChangeNotifierProvider<TransactionsProvider>.value(value: transactions),
            ChangeNotifierProvider<AccountsProvider>.value(value: accounts),
            ChangeNotifierProvider<ConnectivityService>.value(value: FakeConnectivity()),
          ],
          child: const MaterialApp(home: BankSyncScope(child: SizedBox())),
        ),
      ),
      () => MockClient((request) async => jsonResponse(
            request.method == 'POST'
                ? {'status': 'started', 'sync_id': 's', 'retry_after_seconds': 60}
                : {
                    'data': {'terminal': true},
                  },
          )),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 100));
    await tester.pump(const Duration(seconds: 1));

    expect(transactions.syncService.syncs, 1);
    expect(accounts.fetches, 0);
    await tester.pumpWidget(const SizedBox());
  });

  group('after the user changed', () {
    late List<String> calls;
    late _Recording transactions;

    setUp(() {
      calls = [];
      transactions = _Recording(calls);
    });

    Future<void> changeUser() async {
      await Session.end();
      _signIn('ben');
      await _untilReady();
    }

    final saved = Transaction.fromJson(transactionJson());
    final publishes = <String, Future<void> Function() Function()>{
      'a category': () {
        final publisher = CategoryChangePublisher(
          categoriesProvider: CategoriesProvider(),
          transactionsProvider: transactions,
        );
        return () => publisher.publish(
              accessToken: 'anna',
              categories: [models.Category(id: 'food', name: 'Food')],
              replacements: const {'food': null},
            );
      },
      'a merchant': () {
        final publisher = MerchantChangePublisher(
          merchantsProvider: MerchantsProvider(),
          transactionsProvider: transactions,
        );
        return () => publisher.publish(
              accessToken: 'anna',
              merchants: [const ManagedMerchant(id: 'shop', name: 'Shop')],
              replacements: const {},
              asksServerForTransactions: true,
            );
      },
      'a tag': () {
        final publisher = TagChangePublisher(
          tagsProvider: TagsProvider(),
          transactionsProvider: transactions,
        );
        return () => publisher.publish(
              accessToken: 'anna',
              replacements: {'trip': TransactionTag(id: 'trip', name: 'Trip')},
            );
      },
      'an edit': () {
        final publisher = TransactionEditPublisher(
          transactionsProvider: transactions,
          refreshWidgets: ({required accessToken, required changedMonth}) async =>
              calls.add('widgets'),
        );
        return () async {
          await publisher.publish(
            accessToken: 'anna',
            before: saved,
            saved: saved,
            alwaysChangesBudgets: true,
          );
          publisher.syncInBackground(accessToken: 'anna');
        };
      },
      'a transfer': () {
        final publisher = TransferPublisher(transactions: transactions);
        final details = TransferDetails.fromJson(transferDetailsJson());
        return () => publisher.publish(accessToken: 'anna', details: details);
      },
      'an account': () {
        final accounts = AccountsProvider()..setConnectivityService(FakeConnectivity());
        final publisher = AccountChangePublisher(
          accounts: accounts,
          transactions: transactions,
          recalculations: AccountRecalculations(accounts: accounts, signedInUser: () => 'same'),
        );
        return () async {
          await publisher.publish(accessToken: 'anna');
          await publisher.publishCreation(accessToken: 'anna', accountId: 'new');
          await publisher.publishDeletion(accessToken: 'anna', accountId: 'old');
        };
      },
      'a merged duplicate': () {
        final publisher = PendingDuplicatePublisher(transactionsProvider: transactions);
        return () =>
            publisher.publishRemoval(accessToken: 'anna', removedId: 'gone', booked: saved);
      },
      'a linked payment': () {
        // The same person again, with a token of the session that ended
        final publisher =
            LinkedPaymentPublisher(transactions: transactions, signedInUser: () => 'same');
        return () => publisher.publish('anna');
      },
      'a categorized group': () {
        final publisher = QuickCategorizePublisher(
          transactions: transactions,
          isSignedIn: () => true,
          sync: (_) async => calls.add('sync'),
          refreshWidgets: (_) async => calls.add('widgets'),
        );
        return () async {
          await publisher.publish(accessToken: 'anna', transactionIds: {'tx'}, category: null);
          await publisher.publishUnknown(accessToken: 'anna');
        };
      },
    };

    for (final MapEntry(key: change, value: prepare) in publishes.entries) {
      test('$change is published nowhere', () async {
        final client = MockClient((request) async {
          calls.add('${request.method} ${request.url.path}');
          return jsonResponse(<String, Object>{});
        });
        await http.runWithClient(() async {
          await prepare()();
          await pumpEventQueue();
          expect(calls, isNotEmpty, reason: 'It publishes while the user is signed in');

          final publish = prepare();
          await changeUser();
          calls.clear();
          FakeSqflite.install();
          await publish();
          await pumpEventQueue();
        }, () => client);

        expect(calls, isEmpty);
        expect(FakeSqflite.instance.transactions, isEmpty);
      });

      test('$change stops being published when the user changes halfway', () async {
        final client = MockClient((_) async => jsonResponse(<String, Object>{}));
        transactions.onFetch = () async {
          transactions.onFetch = null;
          await changeUser();
        };
        await http.runWithClient(() async {
          await prepare()();
          await pumpEventQueue(times: 100);
        }, () => client);

        expect(calls.where((call) => call == 'fetch for anna').length, lessThanOrEqualTo(1));
      });
    }

    test('a recalculation for the same person signed in again loads nothing', () async {
      final accounts = _CountingAccounts();
      final requests = <String>[];
      final recalculations = AccountRecalculations(
        accounts: accounts,
        signedInUser: () => 'same',
        service: RecalculationService(
          client: MockClient((request) async {
            requests.add(request.method);
            if (requests.length == 2) await changeUser();
            return jsonResponse({'id': 'job', 'status': 'completed', 'in_progress': false});
          }),
        ),
        pause: (_) async {},
      );

      await recalculations.restart(accessToken: 'anna', accountId: 'annas');
      await pumpEventQueue(times: 100);

      expect(requests, ['POST', 'GET']);
      expect(accounts.fetches, 0);
    });
  });
}

class _Recording extends ChangeNotifier implements TransactionsProvider {
  final List<String> calls;
  Future<void> Function()? onFetch;

  _Recording(this.calls);

  @override
  Future<void> fetchTransactions({
    required String accessToken,
    String? accountId,
    bool forceSync = false,
  }) async {
    calls.add('fetch for $accessToken');
    await onFetch?.call();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OvertakenSync extends SyncService {
  int syncs = 0;

  @override
  Future<SyncResult> syncFromServer({required String accessToken, String? accountId}) async {
    syncs++;
    unawaited(Session.end());
    return SyncResult(success: true);
  }
}

class _OvertakenTransactions extends ChangeNotifier implements TransactionsProvider {
  @override
  final _OvertakenSync syncService = _OvertakenSync();
  @override
  bool get isLoading => false;
  @override
  void clearTransactions() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingAccounts extends ChangeNotifier implements AccountsProvider {
  int fetches = 0;

  @override
  List<Account> get accounts => const [];
  @override
  bool get isLoading => false;
  @override
  bool get isInitializing => false;
  @override
  bool get hasLoadFailed => false;
  @override
  bool get needsReload => false;
  @override
  String? get errorMessage => null;
  @override
  void clearAccounts() {}

  @override
  Future<bool> fetchAccounts({required String accessToken, bool forceSync = false}) async {
    fetches++;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
