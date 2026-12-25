import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/merchants_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transaction_splits_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/transaction_edit_screen.dart';
import 'package:sure_mobile/services/transaction_splits_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/feedback.dart';
import '../support/taps.dart';
import '../support/transaction_page.dart';

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  Future<String?> getValidAccessToken() async => 'token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OfflineCategoriesProvider extends CategoriesProvider {
  @override
  Future<void> fetchCategories({required String accessToken}) async {}
}

class _OfflineMerchantsProvider extends MerchantsProvider {
  @override
  Future<void> fetchMerchants({
    required String accessToken,
    bool forceRefresh = false,
  }) async {}
}

class _OfflineTagsProvider extends TagsProvider {
  @override
  Future<void> fetchTags({
    required String accessToken,
    bool forceRefresh = false,
  }) async {}
}

const _lockedChild = "Split entries can't be edited directly. Use Edit split below.";
const _checkingSplit =
    'Checking whether this transaction is split. The fields stay locked until that finishes.';

void main() {
  OfflineTransaction transaction({bool? splitParent, bool? splitChild}) => OfflineTransaction(
        id: 'tx_1',
        localId: 'local_tx_1',
        accountId: 'acct_1',
        name: 'Costco',
        date: '2026-06-01',
        amount: r'$100.00',
        currency: 'USD',
        nature: 'expense',
        splitParent: splitParent,
        splitChild: splitChild,
        syncStatus: SyncStatus.synced,
      );

  late List<http.Request> lookups;
  late Completer<http.Response> lookupResponse;

  Future<void> pumpScreen(WidgetTester tester, OfflineTransaction shown) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    lookups = [];
    lookupResponse = Completer();
    final splits = TransactionSplitsProvider(
      service: TransactionSplitsService(
        client: MockClient((request) {
          lookups.add(request);
          return lookupResponse.future;
        }),
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: _FakeAuthProvider()),
          ChangeNotifierProvider<CategoriesProvider>(create: (_) => _OfflineCategoriesProvider()),
          ChangeNotifierProvider<MerchantsProvider>(create: (_) => _OfflineMerchantsProvider()),
          ChangeNotifierProvider<TagsProvider>(create: (_) => _OfflineTagsProvider()),
          ChangeNotifierProvider<PrivacyProvider>(create: (_) => PrivacyProvider()),
          ChangeNotifierProvider<TransactionsProvider>(create: (_) => TransactionsProvider()),
          ChangeNotifierProvider<TransactionSplitsProvider>.value(value: splits),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TransactionEditScreen(transaction: shown),
        ),
      ),
    );
  }

  bool nameEditable(WidgetTester tester) =>
      tester.widget<TextFormField>(nameField).enabled;

  testWidgets('a row flagged unsplit is editable at once, with no lookup', (tester) async {
    await pumpScreen(tester, transaction(splitParent: false, splitChild: false));

    expect(find.text(_checkingSplit), findsNothing);
    expect(nameEditable(tester), isTrue);
    await toggleMore(tester);
    expect(find.text('Mark as recurring'), findsOneWidget);

    await tester.pump();
    expect(lookups, isEmpty);
  });

  testWidgets('a flagged split child is locked from the first frame', (tester) async {
    await pumpScreen(tester, transaction(splitParent: false, splitChild: true));

    expect(find.text(_lockedChild), findsOneWidget);
    expect(find.text(_checkingSplit), findsNothing);
    expect(nameEditable(tester), isFalse);

    // Its split parts still load
    lookupResponse.complete(http.Response('{"error":"boom"}', 500));
    await tester.pumpAndSettle();
    expect(lookups, hasLength(1));
  });

  testWidgets('a row cached without the flags stays locked until its lookup answers',
      (tester) async {
    await pumpScreen(tester, transaction());
    await tester.pump();

    expect(find.text(_checkingSplit), findsOneWidget);
    expect(nameEditable(tester), isFalse);
    await tester.tap(find.widgetWithText(ListTile, 'More'));
    await pumpAnimations(tester);
    expect(find.text('Mark as recurring'), findsOneWidget);

    lookupResponse.complete(
      http.Response('{"error":"not_found","message":"Transaction is not split"}', 404),
    );
    await tester.pumpAndSettle();

    expect(lookups, hasLength(1));
    expect(find.text(_checkingSplit), findsNothing);
    expect(nameEditable(tester), isTrue);
  });

  testWidgets('saving floats over the page without covering its end', (tester) async {
    await pumpScreen(tester, transaction(splitParent: false, splitChild: false));
    await toggleMore(tester);
    await tester.enterText(nameField, 'Market');
    tester.view.physicalSize = const Size(1080, 1200);
    await tester.pumpAndSettle();

    final save = find.widgetWithText(FloatingActionButton, 'Save');
    expect(save, findsOneWidget);

    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -5000));
    await tester.pumpAndSettle();

    final lastContentBottom = tester.getRect(find.text('Mark as recurring')).bottom;
    expect(lastContentBottom, lessThan(tester.getRect(save).top));
  });

  testWidgets('only a pending transaction offers to find its booking', (tester) async {
    addTearDown(() => TransactionMetaStore.instance.record({'id': 'tx_1'}));
    await pumpScreen(tester, transaction(splitParent: false, splitChild: false));
    await toggleMore(tester);
    expect(find.text('Find the booking'), findsNothing);

    TransactionMetaStore.instance.record({'id': 'tx_1', 'pending': true});
    await pumpScreen(tester, transaction(splitParent: false, splitChild: false));
    await tester.pump();
    expect(find.text('Find the booking'), findsOneWidget);
  });

  testWidgets('unsaved edits keep a pending transaction from being merged', (tester) async {
    addTearDown(() => TransactionMetaStore.instance.record({'id': 'tx_1'}));
    TransactionMetaStore.instance.record({'id': 'tx_1', 'pending': true});
    await pumpScreen(tester, transaction(splitParent: false, splitChild: false));
    await toggleMore(tester);
    final warning = find.textContaining('You have unsaved changes');

    await tester.enterText(notesField, 'Dinner');
    await tapControl(tester, find.text('Find the booking'));
    await tester.pump();
    expect(warning, findsOneWidget);
    expect(find.text('Which transaction is the booking?'), findsNothing);

    await tester.enterText(notesField, '');
    await tapControl(tester, find.text('Find the booking'));
    await tester.pump();
    expect(find.text('Which transaction is the booking?'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('a split child offers no save', (tester) async {
    await pumpScreen(tester, transaction(splitParent: false, splitChild: true));

    expect(find.byType(FloatingActionButton), findsNothing);

    lookupResponse.complete(http.Response('{"error":"boom"}', 500));
    await tester.pumpAndSettle();
  });
}
