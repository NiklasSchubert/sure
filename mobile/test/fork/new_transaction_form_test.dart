import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/category_cache.dart';
import 'package:sure_mobile/fork/category_tile.dart';
import 'package:sure_mobile/fork/device_locale.dart';
import 'package:sure_mobile/fork/new_transaction_form.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/strings/new_transaction_strings.dart';
import 'package:sure_mobile/fork/transaction_color_block.dart';
import 'package:sure_mobile/fork/transaction_figures.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/calculator.dart';
import '../support/category_creation.dart';
import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/feedback.dart';
import '../support/messages.dart';
import '../support/recording_transactions.dart';
import '../support/tag_fakes.dart';
import '../support/taps.dart';
import '../support/transaction_page.dart';
import 'support/app_fonts.dart';
import 'support/transfer_fixtures.dart';

final _food = models.Category(id: 'food', name: 'Food', color: '#4da568', icon: 'utensils');
final _bakery = models.Category(id: 'bakery', name: 'Bakeries', color: '#4da568', parent: _food);
final _rent = models.Category(id: 'rent', name: 'Rent', color: '#6471eb', icon: 'home');

class _FakeAuth extends FakeAuthProvider {
  int signOuts = 0;

  @override
  Future<void> logout() async => signOuts++;
}

void main() {
  const germany = Locale('de', 'DE');
  late RecordingTransactions transactions;
  late _FakeAuth auth;
  late FakeCategoriesProvider categoriesProvider;

  setUpAll(loadAppFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    Session.reset();
    transactions = RecordingTransactions();
    auth = _FakeAuth();
    categoriesProvider = FakeCategoriesProvider([]);
  });

  Future<void> openForm(
    WidgetTester tester, {
    Locale locale = const Locale('en', 'US'),
    List<models.Category>? categories,
    List<Account>? accounts,
    bool isOnline = true,
    bool hidesAmounts = false,
    Size size = const Size(412, 915),
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher
      ..localeTestValue = locale
      ..localesTestValue = [locale]
      ..textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await loadDeviceDateFormats();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<ConnectivityService>.value(
            value: FakeConnectivity(isOnline: isOnline),
          ),
          ChangeNotifierProvider<CategoriesProvider>.value(
            value: categoriesProvider..categories = categories ?? [_food, _bakery, _rent],
          ),
          ChangeNotifierProvider<AccountsProvider>.value(
            value: FakeAccountsProvider(
              accounts ?? [account('giro'), account('yen', currency: 'JPY')],
            ),
          ),
          ChangeNotifierProvider<TagsProvider>.value(value: FakeTagsProvider([])),
          ChangeNotifierProvider<TransactionsProvider>.value(value: transactions),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hidesAmounts)),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            // As in a sheet, which the keyboard covers
            resizeToAvoidBottomInset: false,
            body: NewTransactionForm(account: account('giro')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inBlock(String text) =>
      find.descendant(of: find.byType(TransactionColorBlock), matching: find.text(text));
  Finder button(String label) => find.widgetWithText(FilledButton, label);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tapControl(tester, finder);
    await tester.pumpAndSettle();
  }

  Future<void> pickCategory(WidgetTester tester, String name) =>
      tap(tester, find.widgetWithText(CategoryTile, name).last);

  testWidgets('the button does the missing steps one by one, then saves', (tester) async {
    await openForm(tester);
    expect(inBlock('€0'), findsOneWidget);
    expect(button('Save'), findsNothing);

    await tap(tester, button('Choose category'));
    await pickCategory(tester, 'Rent');
    expect(inBlock('Rent'), findsOneWidget);

    await tap(tester, button('Enter amount'));
    await typeOnCalculator(tester, '400×2');
    await confirmCalculator(tester);
    expect(inBlock('€800.00'), findsOneWidget);
    expect(transactions.created, isEmpty);

    await tap(tester, button('Save'));
    expect(transactions.created.single, {
      'accountId': 'giro',
      'name': 'Expense',
      'date': toApiDate(DateTime.now()),
      'amount': '800',
      'currency': 'EUR',
      'nature': 'expense',
      'categoryId': 'rent',
      'categoryName': 'Rent',
      'merchantId': null,
      'tagIds': isEmpty,
    });
  });

  testWidgets('no category is a choice too, and a dismissed step is still missing',
      (tester) async {
    await openForm(tester);
    await tap(tester, button('Choose category'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(button('Choose category'), findsOneWidget);

    await leaveUncategorized(tester);
    expect(button('Enter amount'), findsOneWidget);
    await tap(tester, button('Enter amount'));
    await typeOnCalculator(tester, '0');
    expect(tester.widget<FilledButton>(confirmKey).onPressed, isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(button('Enter amount'), findsOneWidget);
  });

  testWidgets('"Uncategorized" is marked only once it was chosen', (tester) async {
    bool isMarked() =>
        tester.widget<CategoryTile>(find.widgetWithText(CategoryTile, 'Uncategorized')).selected;

    await openForm(tester);
    expect(inBlock('No category yet'), findsOneWidget);
    await tap(tester, button('Choose category'));
    expect(isMarked(), isFalse);

    await tap(tester, find.widgetWithText(CategoryTile, 'Uncategorized'));
    expect(inBlock('Uncategorized'), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.byType(CategoryIconTile).first));
    await tester.pumpAndSettle();
    expect(isMarked(), isTrue);
  });

  testWidgets('categories that arrive while the sheet is open can be picked', (tester) async {
    final loading = Completer<void>();
    categoriesProvider.fetching = loading.future;
    await openForm(tester, categories: []);
    await tester.tap(button('Choose category'));
    await pumpAnimations(tester);
    expect(find.byType(BusySpinner), findsOneWidget);
    expect(find.byType(NewCategoryTile), findsNothing);

    categoriesProvider.categories = [_rent];
    loading.complete();
    await tester.pumpAndSettle();
    expect(find.byType(BusySpinner), findsNothing);
    expect(find.byType(NewCategoryTile), findsOneWidget);
    await pickCategory(tester, 'Rent');
    expect(inBlock('Rent'), findsOneWidget);
  });

  testWidgets('the category sheet stops waiting when none can be loaded', (tester) async {
    await openForm(tester, categories: []);
    await tap(tester, button('Choose category'));
    expect(find.byType(BusySpinner), findsNothing);
    expect(find.byType(NewCategoryTile), findsOneWidget);
  });

  testWidgets('a subcategory created in the sheet is among the chips', (tester) async {
    await openForm(tester);
    await tap(tester, button('Choose category'));
    await createCategoryInSheet(
      tester,
      models.Category(id: 'market', name: 'Markets', parent: _food),
    );
    await pickCategory(tester, 'Food');
    await pickCategory(tester, 'Bakeries');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Markets'));
    expect(inBlock('Food > Markets'), findsOneWidget);
  });

  testWidgets('a calculation left with a tap outside stays', (tester) async {
    await openForm(tester);
    await leaveUncategorized(tester);
    await tap(tester, button('Enter amount'));
    await typeOnCalculator(tester, '4+5');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(inBlock('€9.00'), findsOneWidget);

    await tester.tap(find.text('€9.00'));
    await tester.pumpAndSettle();
    expect(find.text('4 + 5'), findsOneWidget);
  });

  testWidgets('type, subcategory, title and account go into the transaction', (tester) async {
    await openForm(tester);
    await tester.tap(find.text('Income'));
    await tap(tester, button('Choose category'));
    await pickCategory(tester, 'Food');
    await pickCategory(tester, 'Food');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Bakeries'));
    expect(inBlock('Food > Bakeries'), findsOneWidget);
    await enterAmount(tester, '99.5');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Account yen'));
    expect(inBlock('¥100'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Refund');

    await tap(tester, button('Save'));
    expect(
      transactions.created.single,
      allOf([
        containsPair('accountId', 'yen'),
        containsPair('currency', 'JPY'),
        containsPair('amount', '100'),
        containsPair('nature', 'income'),
        containsPair('categoryId', 'bakery'),
        containsPair('name', 'Refund'),
      ]),
    );
  });

  testWidgets('an amount comes back in full with the account it was entered for', (tester) async {
    await openForm(tester);
    await enterAmount(tester, '99.5');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Account yen'));
    expect(inBlock('¥100'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Account giro'));
    expect(inBlock('€99.50'), findsOneWidget);
  });

  testWidgets('an account the list does not have can still be used', (tester) async {
    await openForm(tester, accounts: []);
    final chip = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Account giro'));
    expect(chip.selected, isTrue);
  });

  testWidgets('offline, the stored categories can be picked', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await CategoryCache.instance.replace([_rent]);
    CategoryCache.instance.clear();
    await openForm(tester, categories: [], isOnline: false);
    await tap(tester, button('Choose category'));
    await pickCategory(tester, 'Rent');
    await enterAmount(tester, '5');
    await tap(tester, button('Save'));

    expect(transactions.created.single, containsPair('categoryId', 'rent'));
  });

  testWidgets('a hidden amount shows only in the calculator', (tester) async {
    await openForm(tester, hidesAmounts: true);
    await enterAmount(tester, '12.5');
    expect(inBlock('€••••'), findsOneWidget);
    expect(find.textContaining('12.5'), findsNothing);
  });

  testWidgets('a German one without a name is saved with its type', (tester) async {
    await openForm(tester, locale: germany);
    final today = DateTime.now();
    expect(find.text(DateFormat.yMMMd('de').format(today)), findsOneWidget);
    expect(find.textContaining('SureApp'), findsNothing);
    await leaveUncategorized(tester);
    await enterAmount(tester, '12,50');
    await tap(tester, button('Speichern'));

    expect(
      transactions.created.single,
      allOf(containsPair('name', 'Ausgabe'), containsPair('amount', '12.5')),
    );
  });

  testWidgets('a picked day is shown in German and sent as ISO', (tester) async {
    await openForm(tester, locale: germany);
    final now = DateTime.now();
    final picked = DateTime(now.year, now.month, now.day == 15 ? 16 : 15);
    await leaveUncategorized(tester);
    await enterAmount(tester, '12,50');

    await tap(tester, find.text(DateFormat.yMMMd('de').format(now)));
    await tester.tap(find.text('${picked.day}'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(DateFormat.yMMMd('de').format(picked)), findsOneWidget);
    await tap(tester, button('Speichern'));

    expect(transactions.created.single, containsPair('date', toApiDate(picked)));
  });

  group('while it is being saved', () {
    Future<void> fillIn(WidgetTester tester) async {
      await openForm(tester);
      await leaveUncategorized(tester);
      await enterAmount(tester, '12.50');
    }

    testWidgets('a second tap does nothing, and a failure shows on the form', (tester) async {
      final answer = Completer<bool>();
      transactions.answer = () => answer.future;
      await fillIn(tester);
      final onPressed = tester.widget<FilledButton>(button('Save')).onPressed!;
      onPressed();
      onPressed();
      await tester.pump();
      expect(spinnerIn<FilledButton>('Save'), findsOneWidget);
      expect(transactions.created, hasLength(1));

      answer.completeError(StateError('database is locked'));
      await tester.pumpAndSettle();
      expect(find.text('Failed to create transaction'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.textContaining('locked'), findsNothing);
      expect(inBlock('€12.50'), findsOneWidget);
      expect(tester.widget<FilledButton>(button('Save')).onPressed, isNotNull);
    });

    testWidgets('a user who left is told when it failed', (tester) async {
      final answer = Completer<bool>();
      transactions.answer = () => answer.future;
      await fillIn(tester);
      await tester.tap(button('Save'));
      await tester.pump();
      await leaveScreen(tester);

      answer.complete(false);
      await tester.pumpAndSettle();
      expectErrorMessage(tester, 'Failed to create transaction');
    });

    testWidgets('an expired session is explained', (tester) async {
      await fillIn(tester);
      auth.token = null;
      await tap(tester, button('Save'));
      expect(find.text('Session expired. Please login again.'), findsOneWidget);
      expect(auth.signOuts, 1);
      expect(transactions.created, isEmpty);
    });
  });

  for (final (name, size, textScale) in [
    ('a small phone with large text', const Size(320, 640), 2.0),
    ('a phone on its side', const Size(800, 360), 1.0),
  ]) {
    testWidgets('fits $name, with and without the keyboard', (tester) async {
      await openForm(tester, size: size, textScale: textScale, locale: germany);
      expect(tester.takeException(), isNull);
      expect(button('Kategorie wählen').hitTestable(), findsOneWidget);

      final title = find.widgetWithText(TextField, 'Name');
      await tester.ensureVisible(title);
      await tester.showKeyboard(title);
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(title.hitTestable(), findsOneWidget);
    });
  }

  test('the name is what was typed, then the merchant, then the type', () {
    const strings = NewTransactionStrings(Locale('en'));

    expect(strings.nameOf(typed: ' Bread ', merchant: 'Bakery', nature: 'expense'), 'Bread');
    expect(strings.nameOf(typed: ' ', merchant: 'Bakery', nature: 'expense'), 'Bakery');
    expect(strings.nameOf(typed: '', merchant: null, nature: 'expense'), 'Expense');
    expect(strings.nameOf(typed: '', merchant: null, nature: 'income'), 'Income');
  });
}
