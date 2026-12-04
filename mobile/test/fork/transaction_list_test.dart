import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/device_locale.dart';
import 'package:sure_mobile/fork/transaction_list.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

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
    Set<String>? selectedIds,
    void Function(OfflineTransaction)? onTap,
    void Function(OfflineTransaction)? onLongPress,
    Future<bool> Function(OfflineTransaction)? confirmDelete,
  }) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => PrivacyProvider(initialHidden: false),
          ),
          ChangeNotifierProvider(create: (_) => AccountsProvider()),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          home: Scaffold(
            body: TransactionList(
              transactions: [synced, pending],
              categoriesById: const {},
              emptyText: 'Nothing',
              onRefresh: () async {},
              onTap: onTap ?? (_) {},
              onAvatarTap: (_) {},
              onLongPress: onLongPress ?? (_) {},
              confirmDelete: confirmDelete ?? (_) async => false,
              selectedIds: selectedIds,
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

  testWidgets('selecting shows a checkbox per row and no swipe',
      (tester) async {
    await pumpList(tester, selectedIds: {'a'});

    final checkboxes = tester.widgetList<Checkbox>(find.byType(Checkbox));
    expect(checkboxes.map((c) => c.value), [true, false]);
    expect(find.byType(Dismissible), findsNothing);
  });

  testWidgets('only synced rows can be swiped away', (tester) async {
    final asked = <OfflineTransaction>[];
    await pumpList(
      tester,
      confirmDelete: (transaction) async {
        asked.add(transaction);
        return false;
      },
    );

    expect(find.byType(Dismissible), findsOneWidget);
    await tester.drag(find.text('Shop a'), const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(asked, [synced]);
    expect(find.text('Shop a'), findsOneWidget);
  });

  testWidgets('every row reports taps, synced or not', (tester) async {
    final tapped = <OfflineTransaction>[];
    await pumpList(tester, onTap: tapped.add);

    await tester.tap(find.text('Shop a'));
    await tester.tap(find.text('Shop b'));

    expect(tapped, [synced, pending]);
  });

  testWidgets('amounts and dates follow the phone, not the app language', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('de', 'DE');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await loadDeviceDateFormats();

    await pumpList(tester);

    expect(find.text('-10,00\u00a0€'), findsNWidgets(2));
    expect(find.text('Sonntag, 15. November'), findsOneWidget);
  });
}
