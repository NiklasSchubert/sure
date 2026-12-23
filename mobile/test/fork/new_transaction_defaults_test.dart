import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/device_locale.dart';
import 'package:sure_mobile/fork/strings/new_transaction_strings.dart';
import 'package:sure_mobile/fork/transaction_figures.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/transaction_form_screen.dart';
import 'package:sure_mobile/services/connectivity_service.dart';

import '../support/category_fakes.dart';
import '../support/feedback.dart';
import '../support/tag_fakes.dart';
import 'support/transfer_fixtures.dart';

class _RecordingTransactions extends FakeTransactionsProvider {
  final created = <({String name, String date, String? notes})>[];
  FutureOr<bool> Function()? answer;

  _RecordingTransactions() : super([]);

  @override
  Future<bool> createTransaction({
    required String accessToken,
    required String accountId,
    required String name,
    required String date,
    required String amount,
    required String currency,
    required String nature,
    String? notes,
    String? categoryId,
    String? categoryName,
    String? merchantId,
    String? merchantName,
    List<String>? tagIds,
    List<String>? tagNames,
  }) async {
    created.add((name: name, date: date, notes: notes));
    return answer?.call() ?? true;
  }
}

void main() {
  const germany = Locale('de', 'DE');
  late _RecordingTransactions transactions;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    transactions = _RecordingTransactions();
  });

  Future<void> openForm(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher
      ..localeTestValue = germany
      ..localesTestValue = const [germany];
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await loadDeviceDateFormats();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: FakeAuthProvider()),
          ChangeNotifierProvider<ConnectivityService>.value(value: FakeConnectivity()),
          ChangeNotifierProvider<CategoriesProvider>.value(value: FakeCategoriesProvider([])),
          ChangeNotifierProvider<TagsProvider>.value(value: FakeTagsProvider([])),
          ChangeNotifierProvider<TransactionsProvider>.value(value: transactions),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: TransactionFormScreen(account: account('giro'))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '12,50');
    await tester.tap(find.text('Mehr'));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Transaktion erstellen'));
    await tester.pumpAndSettle();
  }

  testWidgets('a German one without a name is saved with its type and no note', (tester) async {
    await openForm(tester);
    final today = DateTime.now();
    expect(find.text(DateFormat.yMMMd('de').format(today)), findsOneWidget);
    expect(find.textContaining('SureApp'), findsNothing);

    await save(tester);

    expect(transactions.created, [(name: 'Ausgabe', date: toApiDate(today), notes: null)]);
  });

  testWidgets('a picked day is shown in German and sent as ISO', (tester) async {
    await openForm(tester);
    final now = DateTime.now();
    final picked = DateTime(now.year, now.month, now.day == 15 ? 16 : 15);

    await tester.tap(find.text(DateFormat.yMMMd('de').format(now)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('${picked.day}'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(DateFormat.yMMMd('de').format(picked)), findsOneWidget);
    await save(tester);

    expect(transactions.created.single.date, toApiDate(picked));
  });

  group('while it is being saved', () {
    testWidgets('a second tap does nothing, and a failure shows on the form', (tester) async {
      final answer = Completer<bool>();
      transactions.answer = () => answer.future;
      await openForm(tester);
      final submit = find.ancestor(
        of: find.text('Transaktion erstellen'),
        matching: find.byType(ElevatedButton),
      );
      final onPressed = tester.widget<ElevatedButton>(submit).onPressed!;
      onPressed();
      onPressed();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(transactions.created, hasLength(1));

      answer.completeError(StateError('database is locked'));
      await tester.pumpAndSettle();
      expect(find.text('Transaktion konnte nicht erstellt werden'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.textContaining('locked'), findsNothing);
      expect(find.text('12,50'), findsOneWidget);
    });

    testWidgets('a user who left is told when it failed', (tester) async {
      final answer = Completer<bool>();
      transactions.answer = () => answer.future;
      await openForm(tester);
      await tester.tap(find.text('Transaktion erstellen'));
      await tester.pump();
      await leaveScreen(tester);

      answer.complete(false);
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(SnackBar, 'Transaktion konnte nicht erstellt werden'),
        findsOneWidget,
      );
    });
  });

  test('the name is what was typed, then the merchant, then the type', () {
    const strings = NewTransactionStrings(Locale('en'));

    expect(strings.nameOf(typed: ' Bread ', merchant: 'Bakery', nature: 'expense'), 'Bread');
    expect(strings.nameOf(typed: ' ', merchant: 'Bakery', nature: 'expense'), 'Bakery');
    expect(strings.nameOf(typed: '', merchant: null, nature: 'expense'), 'Expense');
    expect(strings.nameOf(typed: '', merchant: null, nature: 'income'), 'Income');
  });
}
