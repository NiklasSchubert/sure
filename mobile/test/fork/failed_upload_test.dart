import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/downloaded_accounts.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/fork/transactions_tab_screen.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/feedback.dart';
import '../support/tag_fakes.dart';
import '../support/transaction_edit_fixtures.dart';

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  Future<String?> getValidAccessToken() async => 'token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late List<Map<String, Object?>> uploads;
  late FutureOr<http.Response> Function(Map<String, Object?> upload) respond;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await TransactionMetaStore.instance.load();
    await DownloadedAccounts.instance.load();
    DownloadedAccounts.instance.add(null);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    uploads = [];
  });

  http.Response refusal(String message) => jsonResponse(
        {'error': 'validation_failed', 'message': message, 'errors': [message]},
        422,
      );

  Future<void> onList(WidgetTester tester, Future<void> Function() body) {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    FakeSqflite.instance.transactions = [
      OfflineTransaction(
        localId: 'queued',
        accountId: 'checking',
        name: 'Bakery',
        date: toIsoDate(DateTime.now()),
        amount: '12.5',
        currency: 'EUR',
        nature: 'expense',
        categoryId: 'food',
        merchantId: 'gone-merchant',
        merchantName: 'Gone',
        tagIds: const ['gone-tag'],
        tagNames: const ['Gone'],
        syncStatus: SyncStatus.failed,
      ).toDatabaseMap(),
    ];

    final client = MockClient((request) async {
      final isUpload = request.method == 'POST' && request.url.path == '/api/v1/transactions';
      if (!isUpload) return jsonResponse({}, 500);
      final upload = ((jsonDecode(request.body) as Map)['transaction'] as Map).cast<String, Object?>();
      uploads.add(upload);
      return respond(upload);
    });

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
            ChangeNotifierProvider<AuthProvider>(create: (_) => _FakeAuthProvider()),
            ChangeNotifierProvider(create: (_) => AccountsProvider()),
            ChangeNotifierProvider<CategoriesProvider>(create: (_) => FakeCategoriesProvider([])),
            ChangeNotifierProvider<TagsProvider>(create: (_) => FakeTagsProvider([])),
            ChangeNotifierProvider(create: (_) => TransactionsProvider()),
            ChangeNotifierProvider(create: (_) => PrivacyProvider()),
            ChangeNotifierProvider.value(value: bankSync),
            ChangeNotifierProvider.value(value: surePull),
          ],
          child: MaterialApp(
            theme: SureTheme.light,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const TransactionsTabScreen(),
          ),
        ),
      );
      // The metadata was loaded outside the test's fake time
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
      await body();
    }, () => client);
  }

  Future<void> choose(WidgetTester tester, String action) async {
    await tester.tap(find.text('Bakery'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  Map<String, Object?> cached() => FakeSqflite.instance.transactions.single;
  http.Response created() => jsonResponse(
        {...transactionJson(date: toIsoDate(DateTime.now()), origin: appOrigin), 'id': 'new'},
        201,
      );

  testWidgets('trying again leaves out what no longer exists and says so', (tester) async {
    respond = (upload) {
      if (upload.containsKey('tag_ids')) return refusal('Unknown tag id');
      if (upload.containsKey('merchant_id')) return refusal('Unknown merchant id');
      return created();
    };
    await onList(tester, () async {
      await choose(tester, 'Try again');

      expect(uploads, hasLength(3));
      expect(uploads.map((upload) => upload['external_id']).toSet(), {'queued'});
      expect(uploads.last['category_id'], 'food');
      expect(cached(), containsPair('server_id', 'new'));
      expect(cached(), containsPair('sync_status', 'synced'));
      expect(cached(), containsPair('merchant_id', null));
      expect(cached(), containsPair('tag_ids', '[]'));
      expect(cached(), containsPair('category_id', 'food'));
      expect(find.textContaining('tags, merchant'), findsOneWidget);
    });
  });

  testWidgets('trying again after a mere network error leaves nothing out', (tester) async {
    respond = (_) => created();
    await onList(tester, () async {
      await choose(tester, 'Try again');

      expect(uploads.single, containsPair('merchant_id', 'gone-merchant'));
      expect(uploads.single, containsPair('tag_ids', ['gone-tag']));
      expect(find.text('Transaction uploaded'), findsOneWidget);
    });
  });

  for (final (description, answer, reason) in <(String, http.Response Function(), String)>[
    ('another refusal', () => refusal('Date is too old'), 'Date is too old'),
    ('no connection', () => throw http.ClientException('reset'), 'could not be uploaded'),
  ]) {
    testWidgets('it can be tried once more after $description', (tester) async {
      respond = (_) => answer();
      await onList(tester, () async {
        await choose(tester, 'Try again');

        expect(uploads, hasLength(1));
        expect(cached(), containsPair('sync_status', 'failed'));
        expect(find.textContaining(reason), findsOneWidget);

        await choose(tester, 'Try again');
        expect(uploads, hasLength(2));
      });
    });
  }

  testWidgets('its row shows that it is being uploaded', (tester) async {
    final answer = Completer<http.Response>();
    respond = (_) => answer.future;
    await onList(tester, () async {
      await tester.tap(find.text('Bakery'));
      await tester.pumpAndSettle();
      expect(find.byType(BusySpinner), findsNothing);
      await tester.tap(find.text('Try again'));
      await pumpAnimations(tester);
      expect(find.byType(BusySpinner), findsOneWidget);

      answer.complete(created());
      await tester.pumpAndSettle();
      expect(find.byType(BusySpinner), findsNothing);
    });
  });

  testWidgets('discarding removes it without asking the server', (tester) async {
    respond = (_) => created();
    await onList(tester, () async {
      await choose(tester, 'Cancel');
      expect(FakeSqflite.instance.transactions, hasLength(1));

      await choose(tester, 'Discard');
      expect(FakeSqflite.instance.transactions, isEmpty);
      expect(find.text('Bakery'), findsNothing);
      expect(uploads, isEmpty);
    });
  });
}

String toIsoDate(DateTime date) => date.toIso8601String().substring(0, 10);
