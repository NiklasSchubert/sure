import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/downloaded_accounts.dart';
import 'package:sure_mobile/fork/quick_categorize_screen.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/fork/tab_actions.dart';
import 'package:sure_mobile/fork/tag_cache.dart';
import 'package:sure_mobile/fork/text_focus.dart';
import 'package:sure_mobile/fork/transaction_filter.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/fork/transactions_tab_screen.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/models/category.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/models/transaction_tag.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/offline_storage_service.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/feedback.dart';
import '../support/tag_fakes.dart';
import '../support/taps.dart';

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  Future<String?> getValidAccessToken() async => 'token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccountsProvider extends ChangeNotifier implements AccountsProvider {
  @override
  List<Account> get accounts => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CachedTransactionsProvider extends FakeTransactionsProvider {
  _CachedTransactionsProvider() : super([]);

  @override
  bool get isLoading => false;

  @override
  String? get error => 'Failed to update transaction';

  late Completer<bool> updated;
  int updates = 0;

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
  }) {
    updates++;
    return updated.future;
  }

  void announceChange() => notifyListeners();
}

class _FakeStorage implements OfflineStorageService {
  List<OfflineTransaction> transactions = [];
  int? changes;
  int reads = 0;

  @override
  Future<int?> changeCount() async => changes;

  @override
  Future<List<OfflineTransaction>> getTransactions({String? accountId}) async {
    reads++;
    return transactions;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

OfflineTransaction _transaction(
  String name, {
  Map<String, String> tags = const {},
  String? categoryId,
}) {
  final today = DateTime.now().toIso8601String().substring(0, 10);
  return OfflineTransaction(
    id: name,
    localId: 'local-$name',
    accountId: 'checking',
    name: name,
    date: today,
    amount: '€10.00',
    currency: 'EUR',
    nature: 'expense',
    categoryId: categoryId,
    tagIds: tags.keys.toList(),
    tagNames: tags.values.toList(),
    syncStatus: SyncStatus.synced,
  );
}

void main() {
  late _FakeStorage storage;
  late _CachedTransactionsProvider transactionsProvider;
  late FakeTagsProvider tagsProvider;
  late int settingsOpened;

  // The store is shared and loads once, which must not happen inside a widget
  // test: no later one could await it.
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await TransactionMetaStore.instance.load();
    await DownloadedAccounts.instance.load();
    DownloadedAccounts.instance.add(null);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    storage = _FakeStorage()
      ..transactions = [
        _transaction('Hotel', tags: {'trip': 'Trip'}),
        _transaction('Bakery'),
      ];
    transactionsProvider = _CachedTransactionsProvider();
    tagsProvider = FakeTagsProvider([]);
    settingsOpened = 0;
  });

  Future<void> pumpTab(
    WidgetTester tester, {
    TransactionFilter filter = TransactionFilter.none,
    List<Category> categories = const [],
  }) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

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
          ChangeNotifierProvider<AuthProvider>.value(value: _FakeAuthProvider()),
          ChangeNotifierProvider<AccountsProvider>.value(value: _FakeAccountsProvider()),
          ChangeNotifierProvider<CategoriesProvider>.value(value: FakeCategoriesProvider([])..categories = categories),
          ChangeNotifierProvider<TagsProvider>.value(value: tagsProvider),
          ChangeNotifierProvider<TransactionsProvider>.value(value: transactionsProvider),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
          ChangeNotifierProvider.value(value: bankSync),
          ChangeNotifierProvider.value(value: surePull),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorObservers: [TextFocusRelease()],
          home: TabActionsScope(
            onOpenSettings: () => settingsOpened++,
            child: TransactionsTabScreen(storage: storage, initialFilter: filter),
          ),
        ),
      ),
    );
    // Lets the screen go on after the store that was loaded outside the test
    await tester.runAsync(() async {});
    await tester.pumpAndSettle();
  }

  Future<void> chooseTripInFilterSheet(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trip'));
    await tester.pump();
  }

  Future<void> applyFilter(WidgetTester tester) async {
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
  }

  Future<void> closeMenu(WidgetTester tester) async {
    await tester.tapAt(const Offset(5, 1000));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsNothing);
  }

  Future<void> chooseInMenu(WidgetTester tester, String entry) async {
    await openMenu(tester);
    await tester.tap(find.text(entry));
    await tester.pumpAndSettle();
  }

  Future<void> deleteTrip(WidgetTester tester) async {
    storage.transactions = [_transaction('Hotel'), _transaction('Bakery')];
    transactionsProvider.announceChange();
    await tester.pumpAndSettle();
  }

  testWidgets('opens with the filter it is given', (tester) async {
    await pumpTab(tester, filter: const TransactionFilter(tagIds: {'trip'}));

    expect(find.text('Hotel'), findsOneWidget);
    expect(find.text('Bakery'), findsNothing);
  });

  testWidgets('keeps clear of a cutout at the side', (tester) async {
    await pumpTab(tester);
    final before = tester.getRect(find.byType(CategoryAvatar).first).left;

    // Physical pixels, of which two make one
    tester.view.padding = const FakeViewPadding(left: 80);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(CategoryAvatar).first).left, before + 40);
  });

  group('when told that something may have changed', () {
    Future<void> announce(WidgetTester tester) async {
      transactionsProvider.announceChange();
      await tester.pumpAndSettle();
    }

    testWidgets('reads the cache again only after a change to it', (tester) async {
      storage.changes = 1;
      await pumpTab(tester);
      final readsAtStart = storage.reads;

      await announce(tester);
      expect(storage.reads, readsAtStart);

      storage
        ..changes = 2
        ..transactions = [_transaction('Museum')];
      await announce(tester);
      expect(storage.reads, readsAtStart + 1);
      expect(find.text('Museum'), findsOneWidget);
      expect(find.text('Hotel'), findsNothing);
    });

    testWidgets('always reads a cache that does not count its changes', (tester) async {
      await pumpTab(tester);
      final readsAtStart = storage.reads;

      await announce(tester);
      expect(storage.reads, readsAtStart + 1);
    });

    testWidgets('shows what is new beside an unchanged cache', (tester) async {
      storage.changes = 1;
      await pumpTab(tester);
      expect(find.text('Pending'), findsNothing);

      TransactionMetaStore.instance.record({'id': 'Bakery', 'pending': true});
      addTearDown(() => TransactionMetaStore.instance.forget(['Bakery']));
      await announce(tester);
      expect(find.text('Pending'), findsOneWidget);
    });
  });

  group('back', () {
    Future<bool> goBack(WidgetTester tester) async {
      final isTaken = await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
      await tester.pumpAndSettle();
      return isTaken;
    }

    testWidgets('closes the selection, then the search, and only then leaves', (tester) async {
      await pumpTab(tester);
      await tester.tap(find.byTooltip('Search transactions'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Hot');
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Hotel'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);

      expect(await goBack(tester), isTrue);
      expect(find.text('1 selected'), findsNothing);
      expect(find.text('Hot'), findsOneWidget);
      expect(find.text('Bakery'), findsNothing);

      expect(await goBack(tester), isTrue);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Bakery'), findsOneWidget);

      expect(await goBack(tester), isFalse);
    });

    testWidgets('leaves the page of an account once its search is closed', (tester) async {
      await pumpTab(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      final tab = tester.element(find.byType(TransactionsTabScreen));
      final bankSync = tab.read<BankSyncController>();
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => ChangeNotifierProvider.value(
              value: bankSync,
              child: TransactionsTabScreen(storage: storage),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byTooltip('Search transactions'));
      await tester.pumpAndSettle();

      expect(await goBack(tester), isTrue);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(BackButton), findsOneWidget);
      expect(await goBack(tester), isTrue);
      expect(find.byType(BackButton), findsNothing);
    });
  });

  group('the search field', () {
    bool hasFocus(WidgetTester tester) =>
        tester.state<EditableTextState>(find.byType(EditableText)).widget.focusNode.hasFocus;

    Future<void> openSearch(WidgetTester tester) async {
      await pumpTab(tester);
      await tester.tap(find.byTooltip('Search transactions'));
      await tester.pumpAndSettle();
      expect(hasFocus(tester), isTrue);
    }

    testWidgets('stays without focus after a sheet closes', (tester) async {
      await openSearch(tester);
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      await applyFilter(tester);

      expect(hasFocus(tester), isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('stays without focus after rows were selected', (tester) async {
      await openSearch(tester);
      await tester.longPress(find.text('Hotel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();

      expect(hasFocus(tester), isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
    });
  });

  group('hiding amounts', () {
    testWidgets('while searching keeps the query and the focus', (tester) async {
      await pumpTab(tester);
      await tester.tap(find.byTooltip('Search transactions'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'hot');
      await tester.pumpAndSettle();
      expect(find.textContaining('10.00'), findsWidgets);

      void expectSearching() {
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.controller?.text, 'hot');
        expect(field.focusNode?.hasFocus, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(find.text('Hotel'), findsOneWidget);
        expect(find.text('Bakery'), findsNothing);
      }

      await chooseInMenu(tester, 'Hide amounts');
      expect(find.textContaining('10.00'), findsNothing);
      expectSearching();

      await openMenu(tester);
      await closeMenu(tester);
      expectSearching();
    });

    testWidgets('while selecting keeps the selection', (tester) async {
      await pumpTab(tester);
      await tester.longPress(find.text('Hotel'));
      await tester.pumpAndSettle();
      expect(find.textContaining('10.00'), findsWidgets);

      await chooseInMenu(tester, 'Hide amounts');
      expect(find.textContaining('10.00'), findsNothing);
      expect(find.text('1 selected'), findsOneWidget);
      await tester.tap(find.text('Bakery'));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);

      await chooseInMenu(tester, 'Settings');
      expect(settingsOpened, 1);
      expect(find.text('2 selected'), findsOneWidget);
    });
  });

  group('while a change is on its way', () {
    final food = Category(id: 'food', name: 'Food');

    testWidgets('the action of the selection shows it and nothing else can start', (tester) async {
      transactionsProvider.updated = Completer();
      await pumpTab(tester, categories: [food]);
      await tester.longPress(find.text('Hotel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Set category'));
      await tester.pumpAndSettle();
      expect(find.byType(BusySpinner), findsNothing);
      await tapControl(tester, find.text('Food'));
      await pumpAnimations(tester);

      IconButton button(String tooltip) => tester.widget<IconButton>(
            find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(IconButton)),
          );
      expect(button('Set category').icon, isA<BusySpinner>());
      for (final tooltip in ['Set category', 'Set tags', 'Delete', 'Cancel']) {
        expect(button(tooltip).onPressed, isNull, reason: tooltip);
      }
      await tester.tap(find.text('Bakery'));
      await tester.pump();
      expect(find.text('1 selected'), findsOneWidget);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      expect(await navigator.maybePop(), isFalse, reason: 'Back leaves while the action runs');

      transactionsProvider.updated.complete(false);
      await tester.pumpAndSettle();
      expect(find.textContaining('1 failed. Failed to update transaction'), findsOneWidget);
      expect(find.byType(BusySpinner), findsNothing);
      expect(find.text('1 selected'), findsOneWidget);
      expect(button('Set category').onPressed, isNotNull);
    });

    testWidgets('its menu edits date, merchant and notes', (tester) async {
      await pumpTab(tester);
      await tester.longPress(find.text('Bakery'));
      await tester.pumpAndSettle();
      await chooseInMenu(tester, 'Edit date, merchant and notes');

      expect(find.text('Edit 1 transaction'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text('Edit 1 transaction'), findsNothing);
      expect(find.text('1 selected'), findsOneWidget);
    });

    testWidgets('the tags button waits visibly for the tags', (tester) async {
      final tags = Completer<void>();
      tagsProvider.fetching = tags.future;
      await pumpTab(tester);
      await tester.longPress(find.text('Hotel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Set tags'));
      await tester.pump();
      expect(find.byType(BusySpinner), findsOneWidget);

      tags.complete();
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
      expect(find.byType(BusySpinner), findsNothing);
      expect(find.text('Apply'), findsOneWidget);
    });

    testWidgets('a row shows that its category changes', (tester) async {
      transactionsProvider.updated = Completer();
      await pumpTab(tester, categories: [food]);
      await tapControl(tester, find.byType(CategoryAvatar).first);
      await tester.pumpAndSettle();
      await tapControl(tester, find.text('Food'));
      await pumpAnimations(tester);
      expect(find.byType(BusySpinner), findsOneWidget);

      await tester.tap(find.byType(BusySpinner));
      await pumpAnimations(tester);
      expect(find.text('Food'), findsNothing);

      transactionsProvider.updated.complete(false);
      await tester.pumpAndSettle();
      expect(transactionsProvider.updates, 1);
      expect(find.byType(BusySpinner), findsNothing);
      expect(find.text('Failed to update transaction'), findsOneWidget);
    });
  });

  group('categorizing', () {
    const label = 'Categorize transactions';

    testWidgets('is offered while a transaction has no category', (tester) async {
      await pumpTab(tester);
      await openMenu(tester);
      expect(find.text(label), findsOneWidget);
      await closeMenu(tester);

      storage.transactions = [_transaction('Hotel', categoryId: 'travel')];
      transactionsProvider.announceChange();
      await tester.pumpAndSettle();
      await openMenu(tester);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text(label), findsNothing);
    });

    testWidgets('leaves out transfers and excluded transactions', (tester) async {
      final store = TransactionMetaStore.instance;
      store.record({'id': 'To savings', 'kind': 'funds_movement'});
      store.record({'id': 'Ignored', 'excluded': true});
      storage.transactions = [_transaction('To savings'), _transaction('Ignored')];
      await pumpTab(tester);

      await openMenu(tester);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text(label), findsNothing);
    });

    testWidgets('opens its screen', (tester) async {
      await pumpTab(tester);
      await openMenu(tester);
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(QuickCategorizeScreen), findsOneWidget);
    });
  });

  group('filtering by a tag', () {
    testWidgets('ends when the tag is deleted', (tester) async {
      await pumpTab(tester);
      await chooseTripInFilterSheet(tester);
      await applyFilter(tester);
      expect(find.text('Hotel'), findsOneWidget);
      expect(find.text('Bakery'), findsNothing);

      await deleteTrip(tester);
      expect(find.text('Hotel'), findsOneWidget);
      expect(find.text('Bakery'), findsOneWidget);
    });

    testWidgets('does not start with a tag deleted while the sheet was open', (tester) async {
      await pumpTab(tester);
      await chooseTripInFilterSheet(tester);
      await deleteTrip(tester);
      await applyFilter(tester);

      expect(find.text('Hotel'), findsOneWidget);
      expect(find.text('Bakery'), findsOneWidget);
    });
  });

  group('setting tags', () {
    setUp(() async {
      await TagCache.instance.replace([TransactionTag(id: 'garden', name: 'Garden')]);
      storage.transactions = [_transaction('Bakery')];
    });

    Future<void> openPicker(WidgetTester tester) async {
      await pumpTab(tester);
      await tester.longPress(find.text('Bakery'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Set tags'));
      await tester.pumpAndSettle();
    }

    testWidgets('offers the last known tags until they are fetched', (tester) async {
      tagsProvider.hasFetched = false;
      await openPicker(tester);

      expect(find.text('Garden'), findsOneWidget);
    });

    testWidgets('offers none when there are none', (tester) async {
      tagsProvider.hasFetched = true;
      await openPicker(tester);

      expect(find.text('Garden'), findsNothing);
      expect(find.text('No tags yet'), findsOneWidget);
    });
  });
}
