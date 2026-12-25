import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bills_amount.dart';
import 'package:sure_mobile/fork/form_sheet.dart';
import 'package:sure_mobile/fork/new_transaction_sheet.dart';
import 'package:sure_mobile/fork/transaction_list.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/services/preferences_service.dart';
import 'package:sure_mobile/widgets/currency_filter.dart';
import 'package:sure_mobile/widgets/sure_button.dart';

import 'support/app_fonts.dart';
import 'support/phone_harness.dart';
import 'support/transfer_fixtures.dart';

void main() {
  const pageMargin = 16.0;

  setUpAll(loadAppFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({'guides_new_transactions': false});
    PreferencesService.resetForTest();
  });

  void useTextScale(WidgetTester tester, double scale) {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Widget opener(void Function(BuildContext) open) => Scaffold(
        body: Builder(
          builder: (context) => TextButton(onPressed: () => open(context), child: const Text('open')),
        ),
      );

  Future<void> openIn(WidgetTester tester, void Function(BuildContext) open) async {
    await tester.pumpWidget(phoneApp(opener(open)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a row ends as far from the edge as it starts', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(
      phoneApp(const Scaffold(body: ListTile(title: Text('Rent'), trailing: Text('100')))),
    );

    expect(tester.getTopLeft(find.text('Rent')).dx, pageMargin);
    expect(tester.getTopRight(find.text('100')).dx, phoneSize.width - pageMargin);
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('the totals of a month stay apart at text scale $scale', (tester) async {
      usePhone(tester);
      useTextScale(tester, scale);
      OfflineTransaction transaction(String nature) => OfflineTransaction(
            id: nature,
            localId: nature,
            accountId: 'checking',
            name: 'Shop',
            date: '2026-11-15',
            amount: '€24,852.01',
            currency: 'EUR',
            nature: nature,
            syncStatus: SyncStatus.synced,
          );
      await tester.pumpWidget(
        phoneApp(
          Scaffold(
            body: TransactionList(
              transactions: [transaction('expense'), transaction('income')],
              categoriesById: const {},
              emptyText: '',
              onRefresh: () async {},
              detailPageFor: (_) => const SizedBox(),
              onDetailClosed: () {},
              onTap: (_) {},
              onAvatarTap: (_) {},
              onLongPress: (_) {},
              selectedIds: null,
              pairedTransferIds: const {},
            ),
          ),
        ),
      );

      final spent = tester.getRect(find.textContaining('↓'));
      final earned = tester.getRect(find.textContaining('↑'));
      final isBelow = earned.top >= spent.bottom;
      expect(isBelow || earned.left - spent.right >= 8, isTrue);
    });

    testWidgets('a long button fits at text scale $scale', (tester) async {
      usePhone(tester);
      useTextScale(tester, scale);
      await tester.pumpWidget(
        phoneApp(
          Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(pageMargin),
              child: SureButton(
                label: 'Als wiederkehrend markieren',
                leading: const Icon(Icons.repeat),
                onPressed: () {},
              ),
            ),
          ),
        ),
      );

      final button = tester.getRect(find.byType(SureButton));
      expect(button.right, lessThanOrEqualTo(phoneSize.width - pageMargin));
      expect(tester.getRect(find.byType(Text)).right, lessThan(button.right));
    });

    testWidgets('the currencies show their whole text at text scale $scale', (tester) async {
      usePhone(tester);
      useTextScale(tester, scale);
      await tester.pumpWidget(
        phoneApp(
          Scaffold(
            body: CurrencyFilter(
              availableCurrencies: const {'EUR', 'USD'},
              selectedCurrencies: const {},
              onSelectionChanged: (_) {},
            ),
          ),
        ),
      );

      final text = find.text('All');
      final needed = tester.renderObject<RenderBox>(text).getMaxIntrinsicHeight(double.infinity);
      expect(tester.getSize(text).height, needed);
    });

    testWidgets('a new transaction fits at text scale $scale', (tester) async {
      usePhone(tester);
      useTextScale(tester, scale);
      await openIn(tester, (context) => showNewTransactionSheet(context, account('savings')));

      expect(find.text('New Transaction'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a form sheet looks like the stock sheet', (tester) async {
    usePhone(tester);
    const content = SizedBox(height: 200, child: Center(child: Text('content')));

    ({Rect content, Color? color, ShapeBorder? shape}) lookOf() {
      final surface = tester.widget<Material>(
        find
            .ancestor(
              of: find.text('content'),
              matching: find.byWidgetPredicate((w) => w is Material && w.color != Colors.transparent),
            )
            .first,
      );
      return (
        content: tester.getRect(find.text('content')),
        color: surface.color,
        shape: surface.shape,
      );
    }

    await openIn(
      tester,
      (context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => content,
      ),
    );
    final stock = lookOf();
    Navigator.of(tester.element(find.text('content'))).pop();
    await tester.pumpAndSettle();

    await openIn(tester, (context) => showFormSheet<void>(context, builder: (_) => content));
    expect(lookOf(), stock);
  });

  for (final (name, keyboardHeight) in [('the bar', 0.0), ('the keyboard', 300.0)]) {
    testWidgets('the button of a form sheet rests above $name', (tester) async {
      usePhone(tester);
      await openIn(
        tester,
        (context) => showBillAmountSheet(
          context,
          currency: 'EUR',
          centsPerUnit: 100,
          initialCents: 100,
          save: (_) async => null,
        ),
      );
      usePhone(tester, keyboardHeight: keyboardHeight);
      await tester.pumpAndSettle();

      final covered = keyboardHeight > 0 ? keyboardHeight : navigationBarHeight;
      expect(
        tester.getBottomLeft(find.byType(FilledButton)).dy,
        phoneSize.height - covered - pageMargin,
      );
    });
  }
}
