import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/app_accent.dart';
import 'package:sure_mobile/fork/downloaded_accounts.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/calendar_screen.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/contrast.dart';
import '../support/ink.dart';
import '../support/sure_palette.dart';
import 'support/app_fonts.dart';
import 'support/phone_harness.dart' show navigationBarHeight, phoneSize, usePhone;
import 'support/transfer_fixtures.dart' show FakeAccountsProvider, FakeAuthProvider, account;

class _Transactions extends FakeTransactionsProvider {
  final List<String?> loaded = [];

  @override
  final List<Transaction> transactions;

  _Transactions(this.transactions) : super([]);

  @override
  Future<void> fetchTransactions({
    required String accessToken,
    String? accountId,
    bool forceSync = false,
  }) async {
    loaded.add(accountId);
    DownloadedAccounts.instance.add(accountId);
  }
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
  });

  late FakeAccountsProvider accounts;

  Transaction today(String amount) => Transaction.fromJson({
        'id': amount,
        'account': {'id': 'checking'},
        'name': amount,
        'date': DateTime.now().toIso8601String().substring(0, 10),
        'amount': amount,
        'currency': 'EUR',
        'classification': 'expense',
      });

  Future<_Transactions> pump(
    WidgetTester tester, {
    required ThemeData theme,
    List<Transaction> listed = const [],
    double? width,
  }) async {
    final transactions = _Transactions(listed);
    accounts = FakeAccountsProvider([account('checking'), account('savings')]);
    usePhone(tester);
    if (width != null) tester.view.physicalSize = Size(width, phoneSize.height);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: FakeAuthProvider()),
          ChangeNotifierProvider<AccountsProvider>.value(value: accounts),
          ChangeNotifierProvider<TransactionsProvider>.value(value: transactions),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
        ],
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const CalendarScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return transactions;
  }

  testWidgets('another account loads its own month', (tester) async {
    final transactions = await pump(tester, theme: SureTheme.light);
    expect(transactions.loaded, ['checking']);

    final field = tester.getRect(find.byType(InputDecorator));
    await expectInk(tester, position: field.center, shape: field);
    await tester.tapAt(field.center);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('savings').last);
    await tester.pumpAndSettle();
    expect(transactions.loaded, ['checking', 'savings']);
    expect(
      find.descendant(
        of: find.byType(InputDecorator),
        matching: find.textContaining('savings'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the account stays chosen when a sync replaces the accounts', (tester) async {
    final transactions = await pump(tester, theme: SureTheme.light);
    Finder chosen(String name) => find.descendant(
          of: find.byType(InputDecorator),
          matching: find.textContaining(name),
        );
    expect(chosen('checking'), findsOneWidget);

    accounts
      ..accounts = [account('savings'), account('checking')]
      ..notifyListeners();
    await tester.pumpAndSettle();
    expect(chosen('checking'), findsOneWidget);

    accounts
      ..accounts = [account('savings')]
      ..notifyListeners();
    await tester.pumpAndSettle();
    expect(chosen('checking'), findsNothing);
    await tester.tapAt(tester.getCenter(find.byType(InputDecorator)));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('savings').last);
    await tester.pumpAndSettle();
    expect(chosen('savings'), findsOneWidget);
    expect(transactions.loaded, ['checking', 'savings']);
  });

  testWidgets('a large total fits a narrow phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, theme: SureTheme.light, listed: [today('-€123,456.78')], width: 320);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('123,456.78').hitTestable(), findsWidgets);
  });

  for (final accent in AppAccent.values) {
    for (final brightness in Brightness.values) {
      for (final amount in ['€42.10', '-€42.10']) {
        testWidgets('$amount can be read on its day in ${accent.name}, ${brightness.name}',
            (tester) async {
          final theme = SureTheme.fromAccent(accent.color, brightness);
          await pump(tester, theme: theme, listed: [today(amount)]);
          final shown = find.text(amount.startsWith('-') ? '+42.1' : '-42.1');
          final cell = tester.widget<Container>(
            find.ancestor(of: shown, matching: find.byType(Container)).first,
          );
          final fill = Color.alphaBlend(
            (cell.decoration! as BoxDecoration).color!,
            theme.scaffoldBackgroundColor,
          );
          final text = tester.widget<Text>(shown).style!.color!;
          expect(contrast(text, fill), greaterThanOrEqualTo(4.5));
        });
      }
    }
  }

  for (final (name, theme, palette) in [
    ('light', SureTheme.light, lightPalette),
    ('dark', SureTheme.dark, darkPalette),
  ]) {
    testWidgets('the page scrolls to its last day, whose choice can be seen in $name mode',
        (tester) async {
      await pump(tester, theme: theme);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pumpAndSettle();

      final day = find.text('28');
      final cell = find.ancestor(of: day, matching: find.byType(Container)).first;
      BoxDecoration look() => tester.widget<Container>(cell).decoration! as BoxDecoration;
      expect(tester.getRect(cell).bottom, lessThan(phoneSize.height - navigationBarHeight));
      expect(look().border, isNull);

      await tester.tapAt(tester.getCenter(day));
      await tester.pumpAndSettle();
      expect(look().border?.top.color, palette.link);
    });
  }
}
