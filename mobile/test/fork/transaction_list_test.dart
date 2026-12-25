import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/device_locale.dart';
import 'package:sure_mobile/fork/merchant_logo.dart';
import 'package:sure_mobile/fork/transaction_list.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/ink.dart';
import 'support/phone_harness.dart';

void main() {
  OfflineTransaction transaction(
    String id, {
    SyncStatus syncStatus = SyncStatus.synced,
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
      syncStatus: syncStatus,
    );
  }

  final synced = transaction('a');
  final pending = transaction('b', syncStatus: SyncStatus.pending);

  Future<void> pumpList(
    WidgetTester tester, {
    List<OfflineTransaction>? transactions,
    Set<String> pairedTransferIds = const {},
    bool hideAmounts = false,
    Set<String>? selectedIds,
    void Function(OfflineTransaction)? onTap,
    VoidCallback? onDetailClosed,
    void Function(OfflineTransaction)? onLongPress,
    bool isStill = false,
  }) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => PrivacyProvider(initialHidden: hideAmounts),
          ),
          ChangeNotifierProvider(create: (_) => AccountsProvider()),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: isStill),
            child: child!,
          ),
          home: Scaffold(
            body: TransactionList(
              transactions: transactions ?? [synced, pending],
              categoriesById: const {},
              emptyText: 'Nothing',
              onRefresh: () async {},
              detailPageFor: (transaction) => Scaffold(
                appBar: AppBar(),
                body: Text('Detail of ${transaction.name}'),
              ),
              onDetailClosed: onDetailClosed ?? () {},
              onTap: onTap ?? (_) {},
              onAvatarTap: (_) {},
              onLongPress: onLongPress ?? (_) {},
              selectedIds: selectedIds,
              pairedTransferIds: pairedTransferIds,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('long-pressing a synced row starts selecting it', (tester) async {
    final longPressed = <OfflineTransaction>[];
    await pumpList(tester, onLongPress: longPressed.add);

    await tester.longPress(find.text('Shop a'));
    await tester.longPress(find.text('Shop b'));

    expect(longPressed, [synced]);
  });

  testWidgets('a row carries the badge of its merchant', (tester) async {
    final withMerchant = OfflineTransaction(
      id: 'c',
      localId: 'local-c',
      accountId: 'checking',
      name: 'Shop c',
      date: '2026-11-15',
      amount: '€10.00',
      currency: 'EUR',
      nature: 'expense',
      merchantId: 'merchant',
      syncStatus: SyncStatus.synced,
    );
    await pumpList(tester, transactions: [withMerchant]);

    expect(
      tester.widget<MerchantLogoBadge>(find.byType(MerchantLogoBadge)).merchantId,
      'merchant',
    );
  });

  testWidgets('selecting checks a row in place of its avatar, at the same height',
      (tester) async {
    Finder rowOf(String name) =>
        find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first;
    Finder checkIn(String name) =>
        find.descendant(of: rowOf(name), matching: find.byIcon(Icons.check));

    await pumpList(tester);
    final heightBefore = tester.getSize(rowOf('Shop a')).height;
    expect(checkIn('Shop a'), findsNothing);

    await pumpList(tester, selectedIds: {'a'});
    await tester.pumpAndSettle();

    expect(checkIn('Shop a'), findsOneWidget);
    expect(checkIn('Shop b'), findsNothing);
    expect(tester.getSize(rowOf('Shop a')).height, heightBefore);
  });

  testWidgets('a synced row grows into its page; closing it reports back',
      (tester) async {
    final tapped = <OfflineTransaction>[];
    var closedCount = 0;
    await pumpList(tester, onTap: tapped.add, onDetailClosed: () => closedCount++);

    await tester.tap(find.text('Shop a'));
    await tester.pumpAndSettle();

    expect(find.text('Detail of Shop a'), findsOneWidget);
    expect(tapped, isEmpty);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Detail of Shop a'), findsNothing);
    expect(closedCount, 1);
  });

  testWidgets('while a page shrinks into its row, the list does not show through', (tester) async {
    usePhone(tester);
    final transactions = [for (final id in 'abcdefgh'.split('')) transaction(id)];
    await pumpList(tester, transactions: transactions);
    await tester.tap(find.text('Shop a'));
    await tester.pumpAndSettle();
    final pageColor = SureTheme.light.scaffoldBackgroundColor;

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
      final page = find.text('Detail of Shop a');
      if (page.evaluate().isEmpty) break;
      final shrinking = tester.getRect(find.ancestor(of: page, matching: find.byType(FittedBox)));
      final pixels = await ScreenPixels.read(tester);
      final belowText = tester.getRect(page).bottom.ceil() + 1;
      for (var y = belowText; y < shrinking.bottom - 20; y += 4) {
        for (final share in [0.3, 0.5, 0.7]) {
          final position = Offset(shrinking.left + shrinking.width * share, y.toDouble());
          expect(pixels.colorAt(position), isSameColorAs(pageColor), reason: 'frame $frame at $position');
        }
      }
    }
    await tester.pumpAndSettle();
    expect(find.text('Shop a'), findsOneWidget);
  });

  testWidgets('ink and the mark of a selected row have the same rounded shape', (tester) async {
    usePhone(tester);
    Finder rowOf(String name) =>
        find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first;
    await pumpList(tester);
    final shape = tester.getRect(rowOf('Shop a'));
    final besideAvatar = tester.getCenter(find.text('Shop a'));
    await expectInk(tester, position: besideAvatar, shape: shape);

    final resting = await ScreenPixels.read(tester);
    await pumpList(tester, selectedIds: {'a'});
    await tester.pumpAndSettle();
    final selected = await ScreenPixels.read(tester);
    expect(selected.differenceTo(resting), shape);
    expect(selected.differsAt(resting, shape.topLeft + const Offset(1, 1)), isFalse);
    final edge = shape.centerLeft + const Offset(3, 0);
    expect(
      selected.colorAt(edge),
      isSameColorAs(SureTheme.light.colorScheme.secondaryContainer),
    );
  });

  testWidgets('without animations a row opens its page without growing', (tester) async {
    var closedCount = 0;
    await pumpList(tester, isStill: true, onDetailClosed: () => closedCount++);

    await tester.tap(find.text('Shop a'));
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(find.byType(Scaffold).last), tester.getRect(find.byType(Navigator)));
    expect(find.text('Detail of Shop a'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(closedCount, 0);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Detail of Shop a'), findsNothing);
    expect(find.text('Shop a').hitTestable(), findsOneWidget);
    expect(closedCount, 1);
  });

  testWidgets('an unsynced row, or any row while selecting, reports the tap',
      (tester) async {
    final tapped = <OfflineTransaction>[];
    await pumpList(tester, onTap: tapped.add);
    await tester.tap(find.text('Shop b'));
    await pumpList(tester, onTap: tapped.add, selectedIds: {'b'});
    await tester.tap(find.text('Shop a'));
    await tester.pumpAndSettle();

    expect(tapped, [pending, synced]);
    expect(find.textContaining('Detail of'), findsNothing);
  });

  testWidgets('amounts and dates follow the phone, not the app language', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('de', 'DE');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await loadDeviceDateFormats();

    await pumpList(tester);

    expect(find.text('-10,00\u00a0€'), findsNWidgets(2));
    expect(find.text('Sonntag, 15. November'), findsOneWidget);
  });

  group('transfers', () {
    final transferHalf = transaction('transfer-out');

    setUp(() {
      TransactionMetaStore.instance.record({
        'id': 'transfer-out',
        'kind': 'funds_movement',
        'transfer': {'id': 'transfer-1'},
      });
    });

    testWidgets('a row standing for both halves shows ± and a link',
        (tester) async {
      await pumpList(
        tester,
        transactions: [transferHalf],
        pairedTransferIds: {'transfer-out'},
      );

      expect(find.text('±€10.00'), findsOneWidget);
      expect(find.byIcon(Icons.link), findsOneWidget);
    });

    testWidgets('a half listed alone keeps its signed amount and the link',
        (tester) async {
      await pumpList(tester, transactions: [transferHalf]);

      expect(find.text('-€10.00'), findsOneWidget);
      expect(find.byIcon(Icons.link), findsOneWidget);
    });

    testWidgets('a paired amount is masked in privacy mode', (tester) async {
      await pumpList(
        tester,
        transactions: [transferHalf],
        pairedTransferIds: {'transfer-out'},
        hideAmounts: true,
      );

      expect(find.text('±€••••'), findsOneWidget);
    });
  });

  testWidgets('a transaction outside a transfer has no link', (tester) async {
    await pumpList(tester, transactions: [synced]);

    expect(find.text('-€10.00'), findsOneWidget);
    expect(find.byIcon(Icons.link), findsNothing);
  });

  testWidgets('a hold that was probably booked is marked, and nothing without one',
      (tester) async {
    addTearDown(() => TransactionMetaStore.instance.record({'id': 'a', 'kind': 'standard'}));
    TransactionMetaStore.instance.record({'id': 'a', 'pending': true});
    await pumpList(tester, transactions: [synced]);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Duplicate?'), findsNothing);

    TransactionMetaStore.instance.record({'id': 'a', 'pending': true, 'possible_duplicate': true});
    await pumpList(tester, transactions: [synced, transaction('c')]);
    expect(find.text('Duplicate?'), findsOneWidget);
  });

  testWidgets('one-time and excluded transactions are marked, others are not', (tester) async {
    addTearDown(() => TransactionMetaStore.instance.record({'id': 'a', 'kind': 'standard'}));
    final mark = find.bySemanticsLabel(RegExp('One-time expense'));
    double opacity() => tester
        .widget<Opacity>(
          find.ancestor(of: find.text('Shop a'), matching: find.byType(Opacity)).first,
        )
        .opacity;

    TransactionMetaStore.instance.record({'id': 'a', 'kind': 'standard'});
    await pumpList(tester, transactions: [synced]);
    expect(mark, findsNothing);
    expect(opacity(), 1);

    TransactionMetaStore.instance.record({'id': 'a', 'kind': 'one_time', 'excluded': true});
    await pumpList(tester, transactions: [synced, transaction('c')]);
    expect(mark, findsOneWidget);
    expect(opacity(), 0.5);
    expect(find.bySemanticsLabel(RegExp('Shop a, excluded')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Shop c, excluded')), findsNothing);

    // Its parts count instead, so it is not the user who excluded it
    TransactionMetaStore.instance.record({'id': 'a', 'excluded': true, 'split_parent': true});
    await pumpList(tester, transactions: [synced]);
    expect(opacity(), 0.5);
    expect(find.bySemanticsLabel(RegExp('excluded')), findsNothing);
  });

  testWidgets('a long name leaves room for the one-time mark', (tester) async {
    addTearDown(() => TransactionMetaStore.instance.record({'id': 'a', 'kind': 'standard'}));
    TransactionMetaStore.instance.record({'id': 'a', 'kind': 'one_time'});
    final longNamed = OfflineTransaction(
      id: 'a',
      localId: 'local-a',
      accountId: 'checking',
      name: 'Shop ' * 40,
      date: '2026-11-15',
      amount: '€10.00',
      currency: 'EUR',
      nature: 'expense',
      syncStatus: SyncStatus.synced,
    );

    await pumpList(tester, transactions: [longNamed]);

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.emergency).hitTestable(), findsOneWidget);
  });

  testWidgets('totals count a one-time transaction and leave out an excluded one', (tester) async {
    addTearDown(() {
      TransactionMetaStore.instance.record({'id': 'a', 'kind': 'standard'});
      TransactionMetaStore.instance.record({'id': 'c', 'kind': 'standard'});
    });
    TransactionMetaStore.instance.record({'id': 'a', 'kind': 'one_time'});
    TransactionMetaStore.instance.record({'id': 'c', 'kind': 'standard'});
    await pumpList(tester, transactions: [synced, transaction('c')]);
    expect(find.text('↓ €20.00'), findsOneWidget);

    TransactionMetaStore.instance.record({'id': 'c', 'kind': 'standard', 'excluded': true});
    await pumpList(tester, transactions: [synced, transaction('c'), transaction('d')]);
    expect(find.text('↓ €20.00'), findsOneWidget);
  });

  group('transfer review', () {
    tearDown(() {
      TransactionMetaStore.instance.record({'id': 'a', 'kind': 'standard'});
    });

    testWidgets('a possible transfer is marked, and nothing without one', (tester) async {
      await pumpList(tester, transactions: [synced]);
      expect(find.text('Transfer?'), findsNothing);

      TransactionMetaStore.instance.record({'id': 'a', 'kind': 'standard', 'transfer_hint': true});
      await pumpList(tester, transactions: [synced, transaction('c')]);

      expect(find.text('Transfer?'), findsOneWidget);
    });

    testWidgets('an auto-match waiting for review is marked, without a link', (tester) async {
      TransactionMetaStore.instance.record({
        'id': 'a',
        'kind': 'standard',
        'transfer': {'id': 'transfer-2', 'status': 'pending'},
      });
      await pumpList(tester, transactions: [synced]);

      expect(find.text('Auto-matched'), findsOneWidget);
      expect(find.byIcon(Icons.link), findsNothing);
    });
  });
}
