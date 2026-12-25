import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/bulk_transaction_edit.dart';
import 'package:sure_mobile/fork/strings/bulk_edit_strings.dart';
import 'package:sure_mobile/fork/strings/upstream_texts.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/fork/tag_cache.dart';
import 'package:sure_mobile/fork/tag_change_publisher.dart';
import 'package:sure_mobile/fork/tag_creation.dart';
import 'package:sure_mobile/fork/tag_edit_service.dart';
import 'package:sure_mobile/fork/tag_form_screen.dart';
import 'package:sure_mobile/fork/tag_picker_sheet.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/messages.dart';
import '../support/tag_fakes.dart';
import '../support/taps.dart';

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  String? token = 'token';

  @override
  Future<String?> getValidAccessToken() async => token;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _RecordedUpdate = ({String id, String? categoryId, bool clearCategory, List<String>? tagIds});

class _RecordingTransactionsProvider extends TransactionsProvider {
  final List<_RecordedUpdate> updates = [];
  Set<String> failingIds = {};
  Future<void>? answer;

  @override
  String? get error => 'Network error: reset';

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
    await answer;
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
  testWidgets('a new tag can be made without scrolling past many others', (tester) async {
    var asked = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showTagPicker(
              context,
              tagNamesById: {for (var i = 0; i < 200; i++) '$i': 'Tag number $i'},
              selectedIds: const {},
              onNewTag: (_) => asked++,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Tag number 99').hitTestable(), findsNothing);

    await tester.tap(find.text('New tag'));
    expect(asked, 1);
  });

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

  /// With what screens that open other screens need.
  Future<void> pumpInScope(
    WidgetTester tester,
    Future<void> Function(BuildContext context) start, {
    AuthProvider? auth,
  }) async {
    final bankSync = BankSyncController(
      service: BankSyncService(),
      accessToken: () async => null,
      refreshData: () async {},
      isOnline: () => false,
    );
    final surePull = SurePullClock(SyncService());
    addTearDown(bankSync.dispose);
    addTearDown(surePull.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth ?? _FakeAuthProvider()),
          ChangeNotifierProvider<TagsProvider>.value(value: FakeTagsProvider([])),
          ChangeNotifierProvider<TransactionsProvider>.value(value: FakeTransactionsProvider([])),
          ChangeNotifierProvider.value(value: bankSync),
          ChangeNotifierProvider.value(value: surePull),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => start(context),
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

      await tapControl(tester, find.text('Food'));
      await tester.pumpAndSettle();

      expect(transactions.updates, [
        (id: 'a', categoryId: 'food', clearCategory: false, tagIds: null),
        (id: 'b', categoryId: 'food', clearCategory: false, tagIds: null),
      ]);
      expect(
        find.text('Updated 1 transaction, 1 failed, 2 skipped. $networkErrorText'),
        findsOneWidget,
      );
      expect(changed, isTrue);
    });

    testWidgets('tells when the change begins and ends, not while the user picks', (tester) async {
      final working = <bool>[];
      await pumpAndStart(
        tester,
        (context) => setCategoryOnTransactions(
          context,
          transactions: [_transaction('a')],
          categories: [food],
          onWorkingChanged: working.add,
        ),
      );
      final answer = Completer<void>();
      transactions.answer = answer.future;
      expect(working, isEmpty);

      await tapControl(tester, find.text('Food'));
      await tester.pumpAndSettle();
      expect(working, [true]);

      answer.complete();
      await tester.pumpAndSettle();
      expect(working, [true, false]);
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

      await tapControl(tester, find.text('Uncategorized'));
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
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(find.text('Overwrite tags?'), findsNothing);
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
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(
        find.text('Applying this action would overwrite tags in the transaction Shop a'),
        findsOneWidget,
      );
      expect(transactions.updates, isEmpty);

      await tester.tap(find.widgetWithText(TextButton, 'Apply'));
      await tester.pumpAndSettle();

      expect(transactions.updates.map((u) => [u.id, u.tagIds]), [
        ['a', ['t2']],
        ['b', ['t2']],
      ]);
    });

    group('creating a tag from the picker', () {
      late List<String> calls;
      late List<Map<String, String>> serverTags;
      late http.Response Function() onCreate;
      late Set<String>? picked;

      const garden = {'id': 't3', 'name': 'Garden', 'color': '#e99537'};

      setUp(() {
        SharedPreferences.setMockInitialValues({});
        calls = [];
        serverTags = [];
        picked = null;
      });

      Future<void> pumpPicker(WidgetTester tester, {AuthProvider? auth}) async {
        final cache = TagCache();
        final service = TagEditService(
          client: MockClient((request) async {
            if (request.method == 'GET') return http.Response(jsonEncode(serverTags), 200);
            return onCreate();
          }),
        );
        final publisher = TagChangePublisher(
          tagsProvider: FakeTagsProvider(calls),
          transactionsProvider: FakeTransactionsProvider(calls),
          service: service,
          cache: cache,
          database: FakeDatabase([]),
        );
        await pumpInScope(
          tester,
          (context) async => picked = await showTagPicker(
            context,
            tagNamesById: tagNamesById,
            selectedIds: {'t1'},
            cache: cache,
            onNewTag: (onCreated) => openNewTagForm(
              context,
              onCreated: onCreated,
              service: service,
              publisher: publisher,
            ),
          ),
          auth: auth,
        );
      }

      Future<void> saveGarden(WidgetTester tester) async {
        await tester.tap(find.text('New tag'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), 'Garden');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
      }

      FilterChip gardenChip(WidgetTester tester) =>
          tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Garden'));

      testWidgets('selects it at once', (tester) async {
        onCreate = () => http.Response(jsonEncode(garden), 201);
        await pumpPicker(tester);
        expect(find.text('Garden'), findsNothing);
        await saveGarden(tester);

        expect(gardenChip(tester).selected, isTrue);
        expect(calls, contains('fetch tags'));
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(picked, {'t1', 't3'});
      });

      testWidgets('tells in the form that the session ended', (tester) async {
        onCreate = () => throw StateError('nothing is sent');
        await pumpPicker(tester, auth: _FakeAuthProvider()..token = null);
        await saveGarden(tester);

        expectErrorInSaveBar(tester, 'Session expired, sign in again');
      });

      testWidgets('offers it when only the answer got lost', (tester) async {
        onCreate = () {
          serverTags = [garden];
          throw http.ClientException('connection lost');
        };
        await pumpPicker(tester);
        await saveGarden(tester);
        expect(find.text('No connection to the server'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();

        expect(gardenChip(tester).selected, isFalse);
        expect(find.text('Holiday'), findsOneWidget);
      });

      testWidgets('is offered when setting tags on transactions', (tester) async {
        await pumpInScope(
          tester,
          (context) => setTagsOnTransactions(
            context,
            transactions: [_transaction('a')],
            tagNamesById: tagNamesById,
          ),
        );
        await tester.tap(find.text('New tag'));
        await tester.pumpAndSettle();

        expect(find.byType(TagFormScreen), findsOneWidget);
      });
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
      await tester.tap(find.text('Apply'));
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
    const strings = BulkEditStrings(Locale('en'));

    expect(
      strings.tagOverwriteWarning(['Rent', 'Gym', 'Bakery', 'Fuel']),
      'Applying this action would overwrite tags in the transactions Rent, Gym and 2 more',
    );
    expect(
      strings.tagOverwriteWarning(['Rent', 'Gym']),
      'Applying this action would overwrite tags in the transactions Rent, Gym',
    );
  });
}
