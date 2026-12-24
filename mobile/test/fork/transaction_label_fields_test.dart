import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/managed_merchant.dart';
import 'package:sure_mobile/fork/merchant_cache.dart';
import 'package:sure_mobile/fork/merchant_change_publisher.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';
import 'package:sure_mobile/fork/tag_cache.dart';
import 'package:sure_mobile/fork/tag_change_publisher.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/models/transaction_tag.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/merchants_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/transaction_form_screen.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/feedback.dart';
import '../support/merchant_fakes.dart';
import '../support/tag_fakes.dart';
import '../support/transaction_edit_fixtures.dart';

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  Future<String?> getValidAccessToken() async => 'token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeConnectivity extends ChangeNotifier implements ConnectivityService {
  @override
  final bool isOnline;

  _FakeConnectivity({required this.isOnline});

  @override
  bool get isOffline => !isOnline;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _bakery = ManagedMerchant(id: 'm1', name: 'Bakery');
const _butcher = ManagedMerchant(id: 'm2', name: 'Butcher');

void main() {
  final trip = TransactionTag(id: 't1', name: 'Trip');
  final gift = TransactionTag(id: 't2', name: 'Gift');

  late List<http.Request> requests;
  late FutureOr<http.Response> Function(http.Request request) respond;
  late TransactionsProvider transactionsProvider;

  http.Response offline(http.Request _) => throw http.ClientException('offline');
  http.Response created(http.Request _) => jsonResponse({...transactionJson(), 'id': 'new'}, 201);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    await MerchantCache.instance.replace([_butcher, _bakery]);
    await TagCache.instance.replace([trip, gift]);
    requests = [];
    respond = offline;
  });

  Future<void> onForm(
    WidgetTester tester,
    Future<void> Function() body, {
    bool isOnline = false,
  }) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = MockClient((request) async {
      requests.add(request);
      return respond(request);
    });

    return http.runWithClient(() async {
      final connectivity = _FakeConnectivity(isOnline: isOnline);
      transactionsProvider = TransactionsProvider()..setConnectivityService(connectivity);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>(create: (_) => _FakeAuthProvider()),
            ChangeNotifierProvider<ConnectivityService>.value(value: connectivity),
            ChangeNotifierProvider<CategoriesProvider>(create: (_) => FakeCategoriesProvider([])),
            ChangeNotifierProvider<MerchantsProvider>(create: (_) => FakeMerchantsProvider([])),
            ChangeNotifierProvider<TagsProvider>(create: (_) => FakeTagsProvider([])),
            ChangeNotifierProvider(create: (_) => PrivacyProvider()),
            ChangeNotifierProvider<TransactionsProvider>.value(value: transactionsProvider),
          ],
          child: MaterialApp(
            theme: SureTheme.light,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => TransactionFormScreen(
                      account: Account(
                        id: 'checking',
                        name: 'Checking',
                        balance: '0',
                        currency: 'EUR',
                        accountType: 'depository',
                      ),
                    ),
                  ),
                  child: const Text('Add'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await body();
    }, () => client);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> pickMerchant(WidgetTester tester, String name) async {
    await tap(tester, find.widgetWithText(RecurringTapField, 'Merchant'));
    await tap(tester, find.widgetWithText(ListTile, name));
  }

  Future<void> pickTags(WidgetTester tester, List<String> names) async {
    await tap(tester, find.widgetWithText(RecurringTapField, 'Tags'));
    for (final name in names) {
      await tap(tester, find.widgetWithText(FilterChip, name));
    }
    await tap(tester, find.text('Apply'));
  }

  Future<void> submit(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField).first, '12.5');
    await tap(tester, find.text('Create Transaction'));
  }

  Map<String, Object?> queued() => FakeSqflite.instance.transactions.single;

  Map<String, Object?> uploaded() {
    final upload = requests.singleWhere(
      (request) => request.method == 'POST' && request.url.path == '/api/v1/transactions',
    );
    return ((jsonDecode(upload.body) as Map)['transaction'] as Map).cast<String, Object?>();
  }

  testWidgets('offline, merchant and tags wait in the queue and are uploaded later',
      (tester) async {
    await onForm(tester, () async {
      await pickMerchant(tester, 'Bakery');
      await pickTags(tester, ['Trip', 'Gift']);
      expect(find.text('Trip, Gift'), findsOneWidget);

      await submit(tester);

      expect(queued(), containsPair('merchant_id', 'm1'));
      expect(queued(), containsPair('merchant_name', 'Bakery'));
      expect(queued(), containsPair('tag_ids', '["t1","t2"]'));
      expect(queued(), containsPair('tag_names', '["Trip","Gift"]'));
      expect(queued(), containsPair('sync_status', 'pending'));

      respond = created;
      final result = await SyncService().syncPendingTransactions('token');

      expect(result.success, isTrue);
      expect(uploaded(), containsPair('merchant_id', 'm1'));
      expect(uploaded(), containsPair('tag_ids', ['t1', 't2']));
      expect(queued(), containsPair('server_id', 'new'));
      expect(queued(), containsPair('merchant_id', 'm1'));
    });
  });

  testWidgets('what is deleted or merged while it waits is replaced before the upload',
      (tester) async {
    await onForm(tester, () async {
      await pickMerchant(tester, 'Bakery');
      await pickTags(tester, ['Trip', 'Gift']);
      await submit(tester);

      await MerchantChangePublisher(
        merchantsProvider: FakeMerchantsProvider([]),
        transactionsProvider: FakeTransactionsProvider([]),
      ).publish(
        accessToken: 'token',
        merchants: const [_butcher],
        replacements: {'m1': const MerchantReplacement.merged(_butcher)},
      );
      await TagChangePublisher(
        tagsProvider: FakeTagsProvider([]),
        transactionsProvider: FakeTransactionsProvider([]),
      ).publish(accessToken: 'token', replacements: {'t1': null});

      respond = created;
      await SyncService().syncPendingTransactions('token');

      expect(uploaded(), containsPair('merchant_id', 'm2'));
      expect(uploaded(), containsPair('tag_ids', ['t2']));
    });
  });

  testWidgets('online they are part of the first upload', (tester) async {
    respond = (request) => request.method == 'POST' ? created(request) : offline(request);
    await onForm(tester, isOnline: true, () async {
      await pickMerchant(tester, 'Butcher');
      await pickTags(tester, ['Gift']);
      await submit(tester);

      expect(uploaded(), containsPair('merchant_id', 'm2'));
      expect(uploaded(), containsPair('tag_ids', ['t2']));
    });
  });

  testWidgets('without them nothing is sent about them', (tester) async {
    respond = (request) => request.method == 'POST' ? created(request) : offline(request);
    await onForm(tester, isOnline: true, () async {
      await submit(tester);

      expect(uploaded().keys, isNot(contains('merchant_id')));
      expect(uploaded().keys, isNot(contains('tag_ids')));
    });
  });

  testWidgets('a merchant can be removed again, and folding the form keeps the rest',
      (tester) async {
    await onForm(tester, () async {
      await pickMerchant(tester, 'Bakery');
      await pickTags(tester, ['Trip']);
      await tap(tester, find.text('Less'));
      await tap(tester, find.text('More'));
      expect(find.text('Bakery'), findsOneWidget);
      expect(find.text('Trip'), findsOneWidget);

      await tap(tester, find.byTooltip('Remove merchant'));
      expect(find.text('No merchant'), findsOneWidget);

      await submit(tester);
      expect(queued(), containsPair('merchant_id', null));
      expect(queued(), containsPair('tag_ids', '["t1"]'));
    });
  });

  testWidgets('the choices are loaded when the server answers', (tester) async {
    respond = (request) => switch (request.url.path) {
          '/api/v1/merchants' => jsonResponse([
              {'id': 'm3', 'name': 'Florist'},
            ]),
          '/api/v1/tags' => jsonResponse([
              {'id': 't3', 'name': 'Garden', 'color': '#4da568'},
            ]),
          _ => offline(request),
        };
    await onForm(tester, () async {
      await pickMerchant(tester, 'Florist');
      await pickTags(tester, ['Garden']);

      expect(find.text('Florist'), findsOneWidget);
      expect(find.text('Garden'), findsOneWidget);
    });
  });

  testWidgets('a tag deleted on the server can no longer be picked, unless it was already chosen',
      (tester) async {
    await onForm(tester, () async {
      await pickTags(tester, ['Trip']);

      final answer = Completer<http.Response>();
      respond = (request) {
        if (request.url.path == '/api/v1/tags') return answer.future;
        return offline(request);
      };
      await tap(tester, find.widgetWithText(RecurringTapField, 'Tags'));
      await tap(tester, find.widgetWithText(FilterChip, 'Gift'));

      answer.complete(
        jsonResponse([
          {'id': 't3', 'name': 'Garden', 'color': '#4da568'},
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilterChip, 'Gift'), findsNothing);
      expect(find.widgetWithText(FilterChip, 'Trip'), findsOneWidget);

      await tap(tester, find.widgetWithText(FilterChip, 'Garden'));
      await tap(tester, find.text('Apply'));
      expect(find.text('Trip, Garden'), findsOneWidget);
    });
  });

  testWidgets('a tag just created stays when the list of the server arrives', (tester) async {
    await onForm(tester, () async {
      final list = Completer<http.Response>();
      respond = (request) {
        final isCreation = request.method == 'POST';
        if (isCreation) return jsonResponse({'id': 't9', 'name': 'Brand new'}, 201);
        if (request.url.path == '/api/v1/tags') return list.future;
        return offline(request);
      };
      await tap(tester, find.widgetWithText(RecurringTapField, 'Tags'));
      await tap(tester, find.text('New tag'));
      await tester.enterText(find.byType(TextFormField).last, 'Brand new');
      await tap(tester, find.text('Save'));
      list.complete(
        jsonResponse([
          {'id': 't1', 'name': 'Trip'},
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilterChip, 'Gift'), findsNothing);

      await tap(tester, find.text('Apply'));
      expect(find.text('Brand new'), findsOneWidget);
    });
  });

  group('with nothing kept on this device', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      MerchantCache.instance.clear();
      TagCache.instance.clear();
    });

    testWidgets('the tags are loading, fail and can be loaded again', (tester) async {
      await onForm(tester, () async {
        final answer = Completer<http.Response>();
        respond = (_) => answer.future;
        await tester.ensureVisible(find.widgetWithText(RecurringTapField, 'Tags'));
        await tester.tap(find.widgetWithText(RecurringTapField, 'Tags'));
        await pumpAnimations(tester);
        final spinner =
            find.descendant(of: find.byType(BottomSheet), matching: find.byType(BusySpinner));
        expect(spinner, findsOneWidget);
        expect(find.text('No tags yet'), findsNothing);

        answer.complete(jsonResponse({'error': 'boom'}, 500));
        await tester.pumpAndSettle();
        expect(find.text('Could not load the tags'), findsOneWidget);

        respond = (_) => jsonResponse([
              {'id': 't3', 'name': 'Garden'},
            ]);
        await tap(tester, find.text('Try Again'));
        expect(find.widgetWithText(FilterChip, 'Garden'), findsOneWidget);
      });
    });

    testWidgets('the sheet says so when the server has no tags', (tester) async {
      respond = (_) => jsonResponse(<Object>[]);
      await onForm(tester, () async {
        await tap(tester, find.widgetWithText(RecurringTapField, 'Tags'));
        expect(find.text('No tags yet'), findsOneWidget);
      });
    });

    testWidgets('the merchants are loaded before their sheet opens', (tester) async {
      await onForm(tester, () async {
        final answer = Completer<http.Response>();
        respond = (_) => answer.future;
        final field = find.widgetWithText(RecurringTapField, 'Merchant');
        await tester.ensureVisible(field);
        await tester.tap(field);
        await tester.tap(field);
        await pumpAnimations(tester);
        expect(find.byType(BusySpinner), findsOneWidget);
        expect(find.byType(ListTile), findsNothing);
        expect(requests.where((request) => request.url.path == '/api/v1/merchants'), hasLength(1));

        answer.complete(
          jsonResponse([
            {'id': 'm3', 'name': 'Florist'},
          ]),
        );
        await tester.pumpAndSettle();
        await tap(tester, find.widgetWithText(ListTile, 'Florist'));
        expect(find.text('Florist'), findsOneWidget);
      });
    });

    testWidgets('it says why there are no merchants to pick', (tester) async {
      await onForm(tester, () async {
        respond = (_) => jsonResponse({'error': 'boom'}, 500);
        await tap(tester, find.widgetWithText(RecurringTapField, 'Merchant'));
        expect(find.text('Could not load the merchants'), findsOneWidget);
        expect(find.text('No merchants found'), findsNothing);
        expect(find.byType(BusySpinner), findsNothing);
      });
    });
  });

  testWidgets('a new tag can be created from the sheet of the form', (tester) async {
    await onForm(tester, () async {
      respond = (request) => request.method == 'POST'
          ? jsonResponse({'id': 't9', 'name': 'Brand new', 'color': '#4da568'}, 201)
          : offline(request);
      await tap(tester, find.widgetWithText(RecurringTapField, 'Tags'));
      await tap(tester, find.text('New tag'));
      await tester.enterText(find.byType(TextFormField).last, 'Brand new');
      await tap(tester, find.text('Save'));
      await tap(tester, find.text('Apply'));

      expect(find.text('Brand new'), findsOneWidget);
    });
  });
}
