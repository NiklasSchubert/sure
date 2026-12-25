import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/downloaded_accounts.dart';
import 'package:sure_mobile/fork/list_page_parts.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/transaction_splits_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/calendar_screen.dart';

import '../support/category_fakes.dart';
import '../support/feedback.dart';
import '../support/signed_in_auth.dart';
import 'support/account_entries_harness.dart' show FakeAccounts, testAccount;

class _Accounts extends FakeAccounts {
  late Completer<String?> answer = Completer();

  @override
  String? errorMessage;

  _Accounts() : super([]);

  @override
  Future<bool> fetchAccounts({required String accessToken, bool forceSync = false}) async {
    errorMessage = await answer.future;
    if (errorMessage == null) accounts = [testAccount()];
    return errorMessage == null;
  }
}

class _Transactions extends FakeTransactionsProvider {
  _Transactions() : super([]);

  @override
  List<Transaction> get transactions => const [];

  @override
  Future<void> fetchTransactions({
    required String accessToken,
    String? accountId,
    bool forceSync = false,
  }) async =>
      DownloadedAccounts.instance.add(accountId);
}

void main() {
  late _Accounts accounts;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
    accounts = _Accounts();
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: PendingAuthProvider()),
          ChangeNotifierProvider<AccountsProvider>.value(value: accounts),
          ChangeNotifierProvider<TransactionsProvider>.value(value: _Transactions()),
          ChangeNotifierProvider(create: (_) => TransactionSplitsProvider()),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
        ],
        child: const MaterialApp(
          locale: Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CalendarScreen(),
        ),
      ),
    );
    await pumpAnimations(tester);
  }

  testWidgets('accounts that fail to load are no empty month and can be tried again',
      (tester) async {
    await pump(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('15'), findsNothing);

    accounts.answer.complete('Failed to fetch accounts');
    await tester.pumpAndSettle();
    expect(find.byType(PageMessage), findsOneWidget);
    expect(find.text('Konten konnten nicht geladen werden'), findsOneWidget);

    accounts.answer = Completer();
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pump();
    expect(find.byType(BusySpinner), findsOneWidget);
    accounts.answer.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(PageMessage), findsNothing);
    expect(find.text('15'), findsOneWidget);
  });

  testWidgets('a day is one named button to a screen reader', (tester) async {
    await pump(tester);
    accounts.answer.complete(null);
    await tester.pumpAndSettle();
    Matcher day({required bool isSelected}) => containsSemantics(
          label: '15',
          isButton: true,
          isSelected: isSelected,
          hasTapAction: true,
        );

    expect(tester.getSemantics(find.text('15')), day(isSelected: false));
    await tester.tapAt(tester.getCenter(find.text('15')));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(find.text('15')), day(isSelected: true));
  });

  testWidgets('leaving while it loads does no harm', (tester) async {
    await pump(tester);
    await leaveScreen(tester);
    accounts.answer.complete(null);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
