import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/downloaded_accounts.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/fork/transactions_tab_screen.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/calendar_screen.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/tag_fakes.dart';
import '../support/taps.dart';
import '../support/transaction_edit_fixtures.dart';
import 'support/transfer_fixtures.dart' show FakeAccountsProvider, FakeAuthProvider, account;

const _loading = 'Loading your transactions…';
const _failed = 'Your transactions could not be loaded';
const _notLoaded = 'Your transactions are not on this phone yet';
const _empty = 'No transactions this month';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Completer<http.Response> answer;

  http.Response page(List<Map<String, Object?>> transactions) => jsonResponse({
        'transactions': transactions,
        'pagination': {
          'page': 1,
          'per_page': 100,
          'total_count': transactions.length,
          'total_pages': 1,
        },
      });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    Session.reset();
  });

  Future<void> onScreen(
    WidgetTester tester,
    Widget screen,
    Future<void> Function() body,
  ) {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    answer = Completer();
    return http.runWithClient(() async {
      final bankSync = BankSyncController(
        service: BankSyncService(),
        accessToken: () async => null,
        refreshData: () async {},
        isOnline: () => false,
      );
      final surePull = SurePullClock(SyncService());
      addTearDown(bankSync.dispose);
      addTearDown(surePull.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>(create: (_) => FakeAuthProvider()),
            ChangeNotifierProvider<AccountsProvider>(
              create: (_) => FakeAccountsProvider([account('checking')]),
            ),
            ChangeNotifierProvider<CategoriesProvider>(create: (_) => FakeCategoriesProvider([])),
            ChangeNotifierProvider<TagsProvider>(create: (_) => FakeTagsProvider([])),
            ChangeNotifierProvider(create: (_) => TransactionsProvider()),
            ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
            ChangeNotifierProvider.value(value: bankSync),
            ChangeNotifierProvider.value(value: surePull),
          ],
          child: MaterialApp(
            theme: SureTheme.light,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: screen,
          ),
        ),
      );
      expect(find.text(_empty), findsNothing);
      await tester.pump();
      await tester.pump();
      await body();
    }, () => MockClient((request) async {
          final isAsked = request.url.path.endsWith('/transactions');
          if (isAsked) return answer.future;
          return http.Response('', 404);
        }));
  }

  Future<void> receive(WidgetTester tester, http.Response response) async {
    final received = answer;
    answer = Completer();
    received.complete(response);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  group('the transactions tab', () {
    testWidgets('says that it is empty only once it was downloaded', (tester) async {
      await onScreen(tester, const TransactionsTabScreen(), () async {
        expect(find.text(_loading), findsOneWidget);
        expect(find.text(_empty), findsNothing);

        await receive(tester, page([]));
        expect(find.text(_loading), findsNothing);
        expect(find.text(_empty), findsOneWidget);
      });
    });

    testWidgets('offers another try after a failure', (tester) async {
      await onScreen(tester, const TransactionsTabScreen(), () async {
        await receive(tester, http.Response('', 500));
        expect(find.text(_failed), findsOneWidget);
        expect(find.text(_empty), findsNothing);

        await tapControl(tester, find.text('Try Again'));
        await tester.pump();
        expect(find.text(_loading), findsOneWidget);

        final today = DateTime.now().toIso8601String().substring(0, 10);
        await receive(tester, page([transactionJson(date: today)]));
        expect(find.text('Bakery'), findsOneWidget);
      });
    });

    testWidgets('downloads the rest when only some rows are there', (tester) async {
      FakeSqflite.instance.transactions = [cachedTransaction().toDatabaseMap()];
      await onScreen(tester, const TransactionsTabScreen(), () async {
        expect(find.text(_loading), findsOneWidget);
        await receive(tester, page([transactionJson()]));
        expect(find.text(_empty), findsOneWidget);
      });
    });

    testWidgets('does not take cleared data for an empty list', (tester) async {
      await onScreen(tester, const TransactionsTabScreen(), () async {
        await receive(tester, page([]));
        expect(find.text(_empty), findsOneWidget);

        DownloadedAccounts.instance.clear();
        await tester.pump();
        expect(find.text(_empty), findsNothing);
        expect(find.text(_notLoaded), findsOneWidget);
      });
    });
  });

  testWidgets('the calendar shows no zero for what it could not load', (tester) async {
    await onScreen(tester, const CalendarScreen(), () async {
      await receive(tester, http.Response('', 500));
      expect(find.text(_failed), findsOneWidget);
      expect(find.text('–'), findsOneWidget);
      expect(find.textContaining('0.00'), findsNothing);

      await tapControl(tester, find.text('Try Again'));
      await tester.pump();
      await receive(tester, page([]));
      expect(find.text(_failed), findsNothing);
      expect(find.textContaining('0.00'), findsOneWidget);
    });
  });

  group('DownloadedAccounts', () {
    Future<void> sync({String? accountId, Future<void> Function()? meanwhile}) =>
        http.runWithClient(
          () => SyncService().syncFromServer(accessToken: 't', accountId: accountId),
          () => MockClient((_) async {
            await meanwhile?.call();
            return page([]);
          }),
        );

    test('tells one account from all, also after a restart', () async {
      await sync(accountId: 'a');
      final downloaded = DownloadedAccounts.instance;
      expect(downloaded.covers('a'), isTrue);
      expect(downloaded.covers('b'), isFalse);
      expect(downloaded.covers(null), isFalse);

      await pumpEventQueue();
      final restarted = DownloadedAccounts();
      expect(restarted.covers('a'), isFalse);
      await restarted.load();
      expect(restarted.covers('a'), isTrue);

      await sync();
      expect(downloaded.covers('b'), isTrue);
      expect(downloaded.covers(null), isTrue);
    });

    test('does not count a download whose rows were cleared meanwhile', () async {
      await sync(meanwhile: Session.clearLocalData);
      expect(DownloadedAccounts.instance.covers(null), isFalse);
    });

    test('is forgotten when the user signs out', () async {
      await sync();
      await pumpEventQueue();
      await Session.end();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().where((key) => key.contains('downloaded')), isEmpty);
      expect(DownloadedAccounts.instance.covers(null), isFalse);
    });
  });
}
