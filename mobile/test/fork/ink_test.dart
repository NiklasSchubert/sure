import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/category_tile.dart';
import 'package:sure_mobile/fork/ink_above.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';
import 'package:sure_mobile/fork/tag_form_screen.dart';
import 'package:sure_mobile/fork/transaction_list.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/budget.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/budget_category_row.dart';
import 'package:sure_mobile/widgets/net_worth_card.dart';
import 'package:sure_mobile/widgets/sure_button.dart';
import 'package:sure_mobile/widgets/sure_card.dart';
import 'package:sure_mobile/widgets/sure_chip.dart';
import 'package:sure_mobile/widgets/sure_segmented_control.dart';

import '../support/budget_fixtures.dart';
import '../support/ink.dart';
import 'support/app_fonts.dart';
import 'support/phone_harness.dart';

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(WidgetTester tester, Widget child, {ThemeData? theme}) async {
    usePhone(tester);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => PrivacyProvider(initialHidden: false),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme ?? SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: Align(alignment: Alignment.topLeft, child: child),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (name, theme) in [('light', SureTheme.light), ('dark', SureTheme.dark)]) {
    group('in $name mode', () {
      testWidgets('ink lies above an opaque child, and taps beside the child count', (tester) async {
        var taps = 0;
        await pump(
          tester,
          InkAbove(
            onTap: () => taps++,
            margin: const EdgeInsets.all(4),
            borderRadius: BorderRadius.circular(10),
            child: const ColoredBox(
              key: Key('child'),
              color: Colors.blue,
              child: SizedBox.square(dimension: 40),
            ),
          ),
          theme: theme,
        );
        final child = tester.getRect(find.byKey(const Key('child')));

        await expectInk(tester, position: child.center, shape: child);
        expect(taps, 0);
        await tester.tapAt(child.topLeft - const Offset(3, 3));
        expect(taps, 1);
      });

      testWidgets('ink fills a picker field without its error text', (tester) async {
        await pump(
          tester,
          RecurringTapField(label: 'Date', text: 'Today', error: 'Missing', onTap: () {}),
          theme: theme,
        );
        final box = tester.getRect(find.byType(InputDecorator));
        expect(tester.getRect(find.text('Missing')).top, greaterThan(box.bottom));

        await expectInk(tester, position: box.center, shape: box);
      });

      testWidgets('ink fills a picker field around the picture of its choice', (tester) async {
        await pump(
          tester,
          RecurringTapField(
            label: 'Category',
            text: 'None',
            leading: const CategoryAvatar(category: null, size: categoryFieldAvatarSize),
            onTap: () {},
          ),
          theme: theme,
        );
        final box = tester.getRect(find.byType(InputDecorator));
        final tile = tester.getRect(find.byType(CategoryIconTile));
        expect(tile.size, const Size.square(categoryFieldAvatarSize));
        expect(tile.center.dy, box.center.dy);

        await expectInk(tester, position: box.center, shape: box);
      });

      testWidgets('ink fills a select field, which opens wherever it is tapped', (tester) async {
        final picked = <int>[];
        await pump(
          tester,
          RecurringSelect<int>(
            label: 'Month',
            selected: 1,
            options: const {1: 'May', 2: 'June'},
            onSelected: picked.add,
            error: 'Missing',
          ),
          theme: theme,
        );
        final box = tester.getRect(find.byType(InputDecorator));
        expect(tester.getRect(find.text('Missing')).top, greaterThan(box.bottom));

        await expectInk(tester, position: box.center, shape: box);
        await tester.tapAt(box.topLeft + const Offset(20, 3));
        await tester.pumpAndSettle();
        await tester.tap(find.text('June').last);
        await tester.pumpAndSettle();
        expect(picked, [2]);
      });
    });
  }

  testWidgets('a select field without a choice yet is as high and as easy to open',
      (tester) async {
    final picked = <String?>[];
    await pump(
      tester,
      Column(
        spacing: 16,
        children: [
          RecurringSelect<String?>(
            label: 'Chosen',
            selected: 'EUR',
            options: const {'EUR': 'EUR'},
            onSelected: (_) {},
          ),
          RecurringSelect<String?>(
            label: 'Open',
            selected: null,
            options: const {'USD': 'USD'},
            onSelected: picked.add,
          ),
        ],
      ),
    );
    final fields = find.byType(InputDecorator);
    final open = tester.getRect(fields.last);
    expect(open.size, tester.getSize(fields.first));

    await tester.tapAt(open.centerLeft + const Offset(20, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD').last);
    await tester.pumpAndSettle();
    expect(picked, ['USD']);
  });

  testWidgets('the menu of a select field is as wide as the field', (tester) async {
    await pump(
      tester,
      RecurringSelect<int>(
        label: 'Month',
        selected: 1,
        options: const {1: 'May', 2: 'June'},
        onSelected: (_) {},
      ),
    );
    final field = tester.getRect(find.byType(InputDecorator));
    await tester.tapAt(field.center);
    await tester.pumpAndSettle();

    final menu = tester.getRect(
      find.ancestor(of: find.text('June'), matching: find.byType(ListView)),
    );
    expect(menu.left, field.left);
    expect(menu.right, field.right);
  });

  testWidgets('a select field is one named button to a screen reader', (tester) async {
    await pump(
      tester,
      RecurringSelect<int>(
        label: 'Month',
        selected: 1,
        options: const {1: 'May', 2: 'June'},
        onSelected: (_) {},
      ),
    );
    expect(
      tester.getSemantics(find.byType(InputDecorator)),
      containsSemantics(label: 'Month\nMay', isButton: true, hasTapAction: true),
    );
    expect(find.semantics.byAction(SemanticsAction.tap), findsOne);
  });

  testWidgets('the button in a picker field has its own tap and ink', (tester) async {
    final taps = <String>[];
    await pump(
      tester,
      RecurringTapField(
        label: 'Date',
        text: 'Today',
        onTap: () => taps.add('field'),
        trailing: IconButton(
          icon: const Icon(Icons.clear),
          onPressed: () => taps.add('clear'),
        ),
      ),
    );
    final button = tester.getRect(find.byType(IconButton));
    expect(button.size, const Size.square(48));

    await expectInk(tester, position: button.center, shape: button);
    await tester.tapAt(button.center);
    expect(taps, ['clear']);
  });

  testWidgets('the error below a picker field looks as below a text field', (tester) async {
    await pump(
      tester,
      Column(
        spacing: 16,
        children: [
          TextFormField(
            initialValue: 'Text',
            decoration: const InputDecoration(labelText: 'Field', errorText: 'Wrong'),
          ),
          RecurringTapField(label: 'Picker', text: 'Text', error: 'Missing', onTap: () {}),
          RecurringSelect(
            label: 'Select',
            selected: 1,
            options: const {1: 'Text'},
            onSelected: (_) {},
            error: 'Empty',
          ),
        ],
      ),
    );
    ({Offset place, TextStyle? style, Color? label}) lookOf(String label, String error) {
      TextStyle? styleOf(String text) => tester
          .widget<RichText>(find.descendant(of: find.text(text), matching: find.byType(RichText)))
          .text
          .style;
      return (
        place: tester.getTopLeft(find.text(error)) - tester.getTopLeft(find.text(label)),
        style: styleOf(error),
        label: styleOf(label)?.color,
      );
    }

    final expected = lookOf('Field', 'Wrong');
    for (final (label, error) in [('Picker', 'Missing'), ('Select', 'Empty')]) {
      final look = lookOf(label, error);
      expect(look.place, offsetMoreOrLessEquals(expected.place), reason: label);
      expect(look.label, expected.label, reason: label);
      expect(look.style?.color, expected.style?.color, reason: label);
      expect(look.style?.fontSize, expected.style?.fontSize, reason: label);
    }
  });

  testWidgets('ink covers a category tile with its name', (tester) async {
    await pump(
      tester,
      SizedBox(
        width: 80,
        child: CategoryTile(category: null, selected: false, onTap: () {}),
      ),
    );
    final tile = tester.getRect(find.byType(CategoryTile));
    await expectInk(tester, position: tile.center, shape: tile);
  });

  testWidgets('a control with ink above it is one named button to a screen reader', (tester) async {
    await pump(
      tester,
      Column(
        children: [
          SureButton(label: 'Save', onPressed: () {}),
          SizedBox(
            width: 80,
            child: CategoryTile(category: null, selected: false, onTap: () {}),
          ),
          SureSegmentedControl<int>(
            segments: const [SureSegment(value: 1, label: 'All'), SureSegment(value: 2, label: 'Over')],
            selected: 1,
            onChanged: (_) {},
          ),
        ],
      ),
    );
    final tappable = find.semantics.byAction(SemanticsAction.tap).evaluate();
    expect(tappable.map((node) => node.label.split('\n').toSet().single), {'Save', 'Uncategorized', 'All', 'Over'});
    expect(tappable.every((node) => node.hasFlag(SemanticsFlag.isButton)), isTrue);
  });

  testWidgets('the color of a tag shows ink and takes taps on 48 px', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(phoneApp(TagFormScreen(onSave: (_) async => true)));
    await tester.pumpAndSettle();
    final swatch = tester.getRect(find.byType(IconButton).last);

    expect(swatch.size, const Size.square(48));
    await expectInk(
      tester,
      position: swatch.center,
      shape: Rect.fromCircle(center: swatch.center, radius: 16),
    );
  });

  for (final size in SureButtonSize.values) {
    testWidgets('a ${size.name} button shows ink in its shape and is 48 px high', (tester) async {
      var taps = 0;
      await pump(
        tester,
        Column(children: [SureButton(label: 'Save', size: size, onPressed: () => taps++)]),
      );
      final target = tester.getRect(find.byType(SureButton));
      final shape = tester.getRect(find.byType(AnimatedContainer));

      expect(target.height, 48);
      await expectInk(tester, position: shape.center, shape: shape);
      await tester.tapAt(target.topCenter + const Offset(0, 1));
      expect(taps, 1);
    });
  }

  testWidgets('a segment shows ink in its shape and is 48 px high', (tester) async {
    final picked = <int>[];
    await pump(
      tester,
      SureSegmentedControl<int>(
        segments: const [SureSegment(value: 1, label: 'All'), SureSegment(value: 2, label: 'Over')],
        selected: 1,
        onChanged: picked.add,
      ),
    );
    final control = tester.getRect(find.byType(SureSegmentedControl<int>));
    final segment = tester.getRect(find.byType(AnimatedContainer).last);

    expect(control.height, 48);
    await expectInk(tester, position: segment.center, shape: segment);
    await tester.tapAt(Offset(segment.center.dx, control.top + 1));
    expect(picked, [2]);
  });

  testWidgets('a chip is 48 px high', (tester) async {
    await pump(tester, SureChip(label: 'EUR', onSelected: (_) {}));
    expect(tester.getSize(find.byType(SureChip)).height, 48);
  });

  testWidgets('the row and the amount of a budget each show their own ink', (tester) async {
    final taps = <String>[];
    await pump(
      tester,
      SureCard(
        padding: EdgeInsets.zero,
        child: BudgetCategoryRow(
          budgetCategory: BudgetCategory.fromJson(
            budgetCategoryJson(id: 'bc', categoryId: 'cat', name: 'Food', color: '#4da568'),
          ),
          hideAmounts: false,
          onTap: () => taps.add('row'),
          onAmountTap: () => taps.add('amount'),
        ),
      ),
    );
    final row = tester.getRect(find.byType(BudgetCategoryRow));
    final amount = tester.getRect(find.byType(InkWell).last);
    expect(amount.height, greaterThanOrEqualTo(48));
    final text = tester.getRect(find.textContaining(r'$'));
    expect(text.left, tester.getRect(find.text('Food')).left);
    expect(text.left - amount.left, 8);

    await expectInk(tester, position: tester.getCenter(find.text('Food')), shape: row);
    await expectInk(tester, position: amount.center, shape: amount);
    await tester.tapAt(amount.centerLeft + const Offset(1, 0));
    await tester.tapAt(amount.centerRight - const Offset(1, 0));
    await tester.tap(find.text('Food'));
    expect(taps, ['amount', 'amount', 'row']);
  });

  testWidgets('a half of the net worth card shows ink', (tester) async {
    await pump(
      tester,
      NetWorthCard(
        assetTotalsByCurrency: const {'EUR': 10},
        liabilityTotalsByCurrency: const {'EUR': 5},
        currentFilter: AccountFilter.all,
        onFilterChanged: (_) {},
        formatAmount: (currency, amount) => '$amount $currency',
      ),
    );
    final half = find.ancestor(of: find.text('10.0 EUR'), matching: find.byType(InkWell));
    await expectInk(
      tester,
      position: tester.getCenter(half),
      shape: tester.getRect(half),
      isRounded: false,
    );
  });

  group('a transaction', () {
    final transaction = OfflineTransaction(
      id: 'a',
      localId: 'local-a',
      accountId: 'checking',
      name: 'Bakery',
      date: '2026-11-15',
      amount: '€10.00',
      currency: 'EUR',
      nature: 'expense',
      syncStatus: SyncStatus.synced,
    );
    late List<String> taps;

    Future<void> pumpList(WidgetTester tester) {
      taps = [];
      return pump(
        tester,
        ChangeNotifierProvider(
          create: (_) => AccountsProvider(),
          child: TransactionList(
            transactions: [transaction],
            categoriesById: const {},
            emptyText: '',
            onRefresh: () async {},
            detailPageFor: (_) => const Scaffold(),
            onDetailClosed: () {},
            onTap: (_) => taps.add('row'),
            onAvatarTap: (_) => taps.add('avatar'),
            onLongPress: (_) => taps.add('long press'),
            selectedIds: null,
            pairedTransferIds: const {},
          ),
        ),
      );
    }

    for (final textScale in [1.0, 2.0]) {
      testWidgets('keeps 8 px above and below its content at $textScale x', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpList(tester);
        final name = find.text('Bakery');
        final row = tester.getRect(find.ancestor(of: name, matching: find.byType(InkWell)).first);
        final texts = tester.getRect(find.ancestor(of: name, matching: find.byType(Column)).first);
        final content = texts.expandToInclude(tester.getRect(find.byType(CategoryIconTile)));

        expect(content.top - row.top, 8);
        expect(row.bottom - content.bottom, 8);
      });
    }

    testWidgets('shows ink on the tile of its category, which takes taps on 48 px', (tester) async {
      await pumpList(tester);
      final target = tester.getRect(find.byType(InkAbove));
      final tile = tester.getRect(find.byType(CategoryIconTile));

      expect(target.size, const Size.square(48));
      await expectInk(tester, position: tile.center, shape: tile);
      expect(
        tester.getSemantics(find.byType(InkAbove)),
        containsSemantics(label: 'Change category', isButton: true, hasTapAction: true),
      );
      taps.clear();
      await tester.tapAt(target.topLeft + const Offset(1, 1));
      expect(taps, ['avatar']);
    });
  });
}
