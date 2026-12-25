import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/category_cache.dart';
import 'package:sure_mobile/fork/category_tile.dart';
import 'package:sure_mobile/fork/new_transaction_form.dart';
import 'package:sure_mobile/fork/new_transaction_sheet.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/fork/transaction_figures.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/services/preferences_service.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/models/transaction_tag.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';

import '../support/calculator.dart';
import '../support/category_creation.dart';
import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/feedback.dart';
import '../support/recording_transactions.dart';
import '../support/tag_fakes.dart';
import '../support/transaction_page.dart';
import '../support/unsaved_edits.dart';
import 'support/app_fonts.dart';
import 'support/transfer_fixtures.dart';

final _food = models.Category(id: 'food', name: 'Food');
final _bakery = models.Category(id: 'bakery', name: 'Bakeries', parent: _food);
final _rent = models.Category(id: 'rent', name: 'Rent');

void main() {
  late RecordingTransactions transactions;
  late FakeCategoriesProvider categoriesProvider;

  void useSteps({required bool isOn}) {
    SharedPreferences.setMockInitialValues({if (!isOn) 'guides_new_transactions': false});
    PreferencesService.resetForTest();
  }

  setUpAll(loadAppFonts);
  setUp(() {
    useSteps(isOn: false);
    transactions = RecordingTransactions();
    categoriesProvider = FakeCategoriesProvider([]);
    FakeSqflite.install();
    Session.reset();
  });

  bool? isCreated;
  final form = find.byType(NewTransactionForm);
  final transferButton = find.byTooltip('Transfer between accounts');

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();
    expect(form, findsOneWidget);
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    bool isOnline = true,
    Size size = const Size(432, 960),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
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
    isCreated = null;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: FakeAuthProvider()),
          ChangeNotifierProvider<ConnectivityService>.value(value: FakeConnectivity(isOnline: isOnline)),
          ChangeNotifierProvider<TransactionsProvider>.value(value: transactions),
          ChangeNotifierProvider<CategoriesProvider>.value(
            value: categoriesProvider..categories = [_food, _bakery, _rent],
          ),
          ChangeNotifierProvider<AccountsProvider>.value(
            value: FakeAccountsProvider([
              account('checking'),
              account('savings'),
              account('yen', currency: 'JPY'),
            ]),
          ),
          ChangeNotifierProvider<TagsProvider>.value(
            value: FakeTagsProvider([])
              ..hasFetched = true
              ..tags = [TransactionTag(id: 'trip', name: 'Trip')],
          ),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // Below the navigator, where the scope sits in the app
          home: MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: bankSync),
              ChangeNotifierProvider.value(value: surePull),
            ],
            child: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async =>
                      isCreated = await showNewTransactionSheet(context, account('savings')),
                  child: const Text('add'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a new transaction can become a transfer from the same account', (tester) async {
    await pumpPage(tester);
    await openSheet(tester);

    await tester.tap(transferButton);
    await tester.pumpAndSettle();
    expect(find.text('New transfer'), findsOneWidget);
    final from = tester.widget<DropdownButton<String?>>(
      find.byWidgetPredicate((widget) => widget is DropdownButton<String?>).first,
    );
    expect(from.value, 'savings');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(isCreated, isFalse);
  });

  for (final (way, leave) in [
    ('a tap beside it', tapBesideSheet),
    ('its close button', (WidgetTester tester) => tester.tap(find.byIcon(Icons.close))),
    (
      'a swipe',
      (WidgetTester tester) => tester.fling(
            find.text('New Transaction'),
            const Offset(0, 300),
            2000,
          ),
    ),
  ]) {
    testWidgets('$way asks only when something was entered', (tester) async {
      await pumpPage(tester);
      await openSheet(tester);
      await expectNoQuestionBeforeLeaving(tester, form, leave: leave);

      await openSheet(tester);
      await enterAmount(tester, '12');
      await expectQuestionBeforeLeaving(tester, form, leave: leave);
      expect(isCreated, isFalse);
    });
  }

  testWidgets('the sheet stays open until the transaction is created', (tester) async {
    await pumpPage(tester);
    await openSheet(tester);
    final creation = Completer<bool>();
    transactions.answer = () => creation.future;
    await leaveUncategorized(tester);
    await enterAmount(tester, '12');
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tapBesideSheet(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(form, findsOneWidget);
    expect(discardQuestion, findsNothing);

    creation.complete(true);
    await tester.pumpAndSettle();
    expect(form, findsNothing);
    expect(discardQuestion, findsNothing);
    expect(find.text('Transaction created successfully'), findsOneWidget);
    expect(isCreated, isTrue);
  });

  testWidgets('switching to a transfer asks before the entries are lost', (tester) async {
    await pumpPage(tester);
    await openSheet(tester);
    await enterAmount(tester, '12');
    await expectQuestionBeforeLeaving(
      tester,
      find.text('New Transaction'),
      leave: (tester) => tester.tap(transferButton),
    );
    expect(find.text('New transfer'), findsOneWidget);
  });

  group('step by step,', () {
    final next = find.widgetWithText(FilledButton, 'Next');
    final openForm = find.byTooltip('Open the full form');
    final title = find.byType(TextField);

    Finder tile(String name) => find.widgetWithText(CategoryTile, name).last;
    Finder onForm(Finder finder) => find.descendant(of: form, matching: finder);
    Finder button(String label) => find.widgetWithText(FilledButton, label);

    setUp(() => useSteps(isOn: true));

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> goBack(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    Future<void> enterTitle(WidgetTester tester, String text) async {
      await tester.enterText(title.last, text);
      await tap(tester, next);
    }

    Future<void> goToAmount(WidgetTester tester) async {
      await openSheet(tester);
      await enterTitle(tester, 'Bread');
      await tap(tester, tile('Rent'));
      expect(calculator, findsOneWidget);
    }

    for (final (network, isOnline, message) in [
      ('online', true, 'Transaction created successfully'),
      ('offline', false, 'Transaction saved (will sync when online)'),
    ]) {
      testWidgets('title, category, subcategory and amount make a transaction $network',
          (tester) async {
        await pumpPage(tester, isOnline: isOnline);
        await openSheet(tester);
        expect(tester.testTextInput.isVisible, isTrue);
        await tester.enterText(title.last, 'Bread');
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();

        await tap(tester, tile('Food'));
        expect(find.widgetWithText(CategoryTile, 'Rent'), findsNothing);
        await tap(tester, tile('Bakeries'));
        await typeOnCalculator(tester, '4.5×2');
        await confirmCalculator(tester);

        expect(
          transactions.created.single,
          allOf([
            containsPair('accountId', 'savings'),
            containsPair('name', 'Bread'),
            containsPair('categoryId', 'bakery'),
            containsPair('amount', '9'),
            containsPair('nature', 'expense'),
          ]),
        );
        expect(form, findsNothing);
        expect(calculator, findsNothing);
        expect(find.text(message), findsOneWidget);
        expect(isCreated, isTrue);
      });
    }

    testWidgets('a category without subcategories leads straight to the amount', (tester) async {
      await pumpPage(tester);
      await goToAmount(tester);
      expect(find.byType(CategoryTile), findsNothing);
    });

    for (final (parent, siblings) in [('Rent', <String>[]), ('Food', ['Bakeries'])]) {
      final hasSubcategories = siblings.isNotEmpty;
      testWidgets(
          'a new subcategory is offered below a parent ${hasSubcategories ? 'with' : 'without'} others',
          (tester) async {
        await pumpPage(tester);
        await openSheet(tester);
        await tap(tester, next);
        await createCategoryInSheet(
          tester,
          models.Category(id: 'new', name: 'Fresh', parent: parent == 'Rent' ? _rent : _food),
        );
        // It is loaded again after the creation
        CategoryCache.instance.clear();
        categoriesProvider
          ..categories = []
          ..notifyListeners();
        await tester.pump();

        await tap(tester, tile(parent));
        for (final name in [parent, ...siblings, 'Fresh']) {
          expect(find.widgetWithText(CategoryTile, name), findsOneWidget);
        }
        await tap(tester, tile('Fresh'));
        expect(calculator, findsOneWidget);
        await goBack(tester);
        expect(onForm(find.widgetWithText(ChoiceChip, 'Fresh')), findsOneWidget);
      });
    }

    testWidgets('no category looks chosen before one is', (tester) async {
      await pumpPage(tester);
      await openSheet(tester);
      await tap(tester, next);
      expect(tester.widget<CategoryTile>(tile('Uncategorized')).selected, isFalse);
    });

    testWidgets('title and category can stay empty', (tester) async {
      await pumpPage(tester);
      await openSheet(tester);
      await tap(tester, next);
      await tap(tester, tile('Uncategorized'));
      await typeOnCalculator(tester, '5');
      await confirmCalculator(tester);
      expect(
        transactions.created.single,
        allOf(containsPair('name', 'Expense'), containsPair('categoryId', null)),
      );
    });

    testWidgets('type, date and account can be corrected with the amount', (tester) async {
      await pumpPage(tester);
      await goToAmount(tester);
      await typeOnCalculator(tester, '99.5');
      await tap(tester, find.text('Income').last);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Account yen').last);
      expect(find.descendant(of: calculator, matching: find.text('¥100')), findsOneWidget);

      final now = DateTime.now();
      final picked = DateTime(now.year, now.month, now.day == 15 ? 16 : 15);
      await tap(tester, find.byTooltip('Date'));
      await tester.tap(find.text('${picked.day}'));
      await tap(tester, find.text('OK'));
      await confirmCalculator(tester);

      expect(
        transactions.created.single,
        allOf([
          containsPair('nature', 'income'),
          containsPair('accountId', 'yen'),
          containsPair('currency', 'JPY'),
          containsPair('amount', '100'),
          containsPair('date', toApiDate(picked)),
        ]),
      );
    });

    for (final (way, leaveStep) in [
      ('back', goBack),
      ('its button', (WidgetTester tester) => tap(tester, openForm)),
      (
        'a tap beside it',
        (WidgetTester tester) async {
          await tapBesideSheet(tester);
          await tester.pumpAndSettle();
        }
      ),
    ]) {
      testWidgets('each step leads to the form through $way and keeps the entries',
          (tester) async {
        await pumpPage(tester);
        await openSheet(tester);
        await tester.enterText(title.last, 'Bread');
        await leaveStep(tester);
        expect(next, findsNothing);
        expect(onForm(find.text('Bread')), findsOneWidget);
        await tapBesideSheet(tester);
        await tester.pumpAndSettle();
        await tap(tester, find.widgetWithText(TextButton, 'Discard'));
        expect(form, findsNothing);

        await openSheet(tester);
        await enterTitle(tester, 'Bread');
        await leaveStep(tester);
        expect(find.byType(CategoryTile), findsNothing);
        expect(onForm(find.text('Bread')), findsOneWidget);
        expect(button('Choose category'), findsOneWidget);
        await tapBesideSheet(tester);
        await tester.pumpAndSettle();
        await tap(tester, find.widgetWithText(TextButton, 'Discard'));

        await openSheet(tester);
        await enterTitle(tester, 'Bread');
        await tap(tester, tile('Food'));
        await leaveStep(tester);
        expect(find.byType(CategoryTile), findsNothing);
        expect(onForm(find.text('Food')), findsOneWidget);
        expect(button('Enter amount'), findsOneWidget);
        await tapBesideSheet(tester);
        await tester.pumpAndSettle();
        await tap(tester, find.widgetWithText(TextButton, 'Discard'));

        await goToAmount(tester);
        await typeOnCalculator(tester, '4+5');
        await leaveStep(tester);
        expect(calculator, findsNothing);
        expect(onForm(find.text('€9.00')), findsOneWidget);
        expect(onForm(find.text('Bread')), findsOneWidget);
        await tap(tester, button('Save'));
        expect(
          transactions.created.single,
          allOf(containsPair('amount', '9'), containsPair('categoryId', 'rent')),
        );
        expect(isCreated, isTrue);
      });
    }

    testWidgets('an unfinished calculation goes on where it was left', (tester) async {
      await pumpPage(tester);
      await goToAmount(tester);
      await typeOnCalculator(tester, '12÷0');
      await goBack(tester);
      await tap(tester, button('Enter amount'));
      expect(find.text('12 ÷ 0'), findsOneWidget);
      await typeOnCalculator(tester, '.5');
      await confirmCalculator(tester);
      expect(onForm(find.text('€24.00')), findsOneWidget);
    });

    testWidgets('leaving altogether asks only when something was entered', (tester) async {
      await pumpPage(tester);
      await openSheet(tester);
      await goBack(tester);
      await expectNoQuestionBeforeLeaving(tester, form, leave: tapBesideSheet);

      await openSheet(tester);
      await tester.enterText(title.last, 'Bread');
      await goBack(tester);
      await expectQuestionBeforeLeaving(tester, form, leave: tapBesideSheet);
      expect(isCreated, isFalse);
    });

    testWidgets('a transfer can be made instead, after a question about a title',
        (tester) async {
      await pumpPage(tester);
      final transfer = find.text('Transfer between accounts');
      await openSheet(tester);
      await tap(tester, transfer);
      expect(find.text('New transfer'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await openSheet(tester);
      await tester.enterText(title.last, 'Bread');
      await tester.pump();
      await tap(tester, transfer);
      expect(discardQuestion, findsOneWidget);
      await tap(tester, find.widgetWithText(TextButton, 'Keep editing'));
      expect(onForm(find.text('Bread')), findsOneWidget);
    });

    testWidgets('it saves once, cannot be left meanwhile, and says why it failed',
        (tester) async {
      final creation = Completer<bool>();
      transactions.answer = () => creation.future;
      await pumpPage(tester);
      await goToAmount(tester);
      await typeOnCalculator(tester, '5');
      final save = tester.widget<FilledButton>(confirmKey).onPressed!;
      save();
      save();
      await tester.pump();
      expect(transactions.created, hasLength(1));
      expect(spinnerIn<FilledButton>('Save'), findsWidgets);

      await tapBesideSheet(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(calculator, findsOneWidget);
      expect(discardQuestion, findsNothing);

      creation.complete(false);
      await tester.pumpAndSettle();
      final failure = find.text('Failed to create transaction');
      expect(find.descendant(of: calculator, matching: failure), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      transactions.answer = null;
      await confirmCalculator(tester);
      expect(transactions.created, hasLength(2));
      expect(form, findsNothing);
      expect(isCreated, isTrue);
    });

    testWidgets('two quick taps on Next skip nothing', (tester) async {
      await pumpPage(tester);
      await openSheet(tester);
      final goOn = tester.widget<FilledButton>(next).onPressed!;
      goOn();
      goOn();
      await tester.pumpAndSettle();
      expect(tile('Food'), findsOneWidget);
      expect(form, findsOneWidget);
    });

    for (final (name, size, textScale) in [
      ('a small phone with large text', const Size(320, 640), 2.0),
      ('a phone on its side', const Size(800, 360), 1.0),
    ]) {
      testWidgets('every step fits $name', (tester) async {
        await pumpPage(tester, size: size, textScale: textScale);
        await openSheet(tester);
        tester.view.viewInsets = const FakeViewPadding(bottom: 200);
        await tester.pumpAndSettle();
        expect(title.last.hitTestable(), findsOneWidget);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.ensureVisible(next);
        await tap(tester, next);
        await tester.ensureVisible(tile('Rent'));
        await tap(tester, tile('Rent'));
        for (final key in [calculatorKey('1').last, calculatorKey('+').last, confirmKey]) {
          expect(key.hitTestable(), findsOneWidget);
        }
        await typeOnCalculator(tester, '12+3');
        await tester.pumpAndSettle();
        final result = find.descendant(of: calculator, matching: find.text('€15.00'));
        expect(result.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
