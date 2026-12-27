import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/strings/transaction_reporting_strings.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/fork/transaction_reporting_saver.dart';
import 'package:sure_mobile/fork/transfer_details_section.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/models/transaction_split.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/merchants_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transaction_splits_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/transaction_edit_screen.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/services/transaction_splits_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_button.dart';

import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/feedback.dart';
import '../support/merchant_fakes.dart';
import '../support/tag_fakes.dart';
import '../support/transaction_edit_fixtures.dart';
import '../support/transaction_page.dart';
import 'support/transfer_fixtures.dart' show transferDetailsJson;

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  String? token = 'token';

  @override
  Future<String?> getValidAccessToken() async => token;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeConnectivity extends ChangeNotifier implements ConnectivityService {
  @override
  bool isOnline = true;

  @override
  bool get isOffline => !isOnline;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _strings = TransactionReportingStrings(Locale('en'));

/// The transaction as the server answers it.
Map<String, Object?> _answer({String kind = 'standard', bool excluded = false}) =>
    transactionJson(kind: kind, excluded: excluded);

void main() {
  late List<http.Request> requests;
  late List<String> calls;
  late FutureOr<http.Response> Function(http.Request request) respond;
  late _FakeAuthProvider auth;
  late _FakeConnectivity connectivity;
  late http.Client client;
  late TransactionSplitsProvider splits;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    recordMeta({...manualOrigin, 'kind': 'standard'});
    addTearDown(() => recordMeta(manualOrigin));
    requests = [];
    calls = [];
    respond = (_) => jsonResponse(_answer());
    auth = _FakeAuthProvider();
    connectivity = _FakeConnectivity();
    client = MockClient((request) async {
      // Asked for whenever the page opens, and tested with its section
      if (request.url.path.endsWith('/transactions/tx/details')) return http.Response('', 404);
      requests.add(request);
      return respond(request);
    });
    splits = TransactionSplitsProvider(service: TransactionSplitsService(client: client));
  });

  Future<void> onPage(
    WidgetTester tester,
    Future<void> Function() body, {
    OfflineTransaction? transaction,
  }) {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    return http.runWithClient(() async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<ConnectivityService?>.value(value: connectivity),
            ChangeNotifierProvider<CategoriesProvider>(create: (_) => FakeCategoriesProvider([])),
            ChangeNotifierProvider<MerchantsProvider>(create: (_) => FakeMerchantsProvider([])),
            ChangeNotifierProvider<TagsProvider>(create: (_) => FakeTagsProvider([])),
            ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
            ChangeNotifierProvider<TransactionsProvider>(
              create: (_) => FakeTransactionsProvider(calls),
            ),
            ChangeNotifierProvider.value(value: splits),
          ],
          child: MaterialApp(
            theme: SureTheme.light,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          TransactionEditScreen(transaction: transaction ?? cachedTransaction()),
                    ),
                  ),
                  child: const Text('List'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('List'));
      await tester.pumpAndSettle();
      await body();
    }, () => client);
  }

  const excluded = ValueKey(ReportingSwitch.excluded);
  const oneTime = ValueKey(ReportingSwitch.oneTime);
  final page = find.byType(TransactionEditScreen);
  SwitchListTile tile(WidgetTester tester, Key key) =>
      tester.widget<SwitchListTile>(find.byKey(key));
  bool isOn(WidgetTester tester, Key key) => tile(tester, key).value;
  Iterable<http.Request> patches() => requests.where((request) => request.method == 'PATCH');
  List<Object?> sent() => [for (final request in patches()) jsonDecode(request.body)];

  testWidgets('excluding saves at once and keeps what was typed', (tester) async {
    respond = (_) => jsonResponse(_answer(excluded: true));
    final revisionBefore = categoryRevision.value;
    await onPage(tester, () async {
      expect(isOn(tester, excluded), isFalse);
      expect(find.text(_strings.excludeDescription), findsOneWidget);
      await tester.enterText(nameField, 'Typed');

      await tester.tap(find.byKey(excluded));
      await tester.pumpAndSettle();

      expect(patches().single.url.path, '/api/v1/transactions/tx/reporting');
      expect(sent(), [
        {'excluded': true},
      ]);
      expect(isOn(tester, excluded), isTrue);
      expect(page, findsOneWidget);
      expect(find.text('Typed'), findsOneWidget);
      expect(TransactionMetaStore.instance.get('tx').excluded, isTrue);
      expect(FakeSqflite.instance.transactions.single['excluded'], 1);
      expect(categoryRevision.value, revisionBefore + 1);
      expect(calls, ['reload transactions', 'sync transactions']);
    });
  });

  testWidgets('switching back brings the budgets up to date as well', (tester) async {
    respond = (request) {
      final isOneTime = (jsonDecode(request.body) as Map)['one_time'] == true;
      return jsonResponse(_answer(kind: isOneTime ? 'one_time' : 'standard'));
    };
    final revisionBefore = categoryRevision.value;
    await onPage(tester, () async {
      expect(find.text('One-time expense'), findsOneWidget);
      await tester.tap(find.byKey(oneTime));
      await tester.pumpAndSettle();
      expect(isOn(tester, oneTime), isTrue);
      expect(categoryRevision.value, revisionBefore + 1);

      await tester.tap(find.byKey(oneTime));
      await tester.pumpAndSettle();
      expect(isOn(tester, oneTime), isFalse);
      expect(categoryRevision.value, revisionBefore + 2);
      expect(sent(), [
        {'one_time': true},
        {'one_time': false},
      ]);
    });
  });

  testWidgets('shows what is set already', (tester) async {
    recordMeta({...manualOrigin, 'kind': 'one_time', 'excluded': true});
    await onPage(tester, transaction: cachedTransaction(nature: 'income'), () async {
      expect(isOn(tester, excluded), isTrue);
      expect(isOn(tester, oneTime), isTrue);
      expect(find.text('One-time income'), findsOneWidget);
    });
  });

  testWidgets('switching twice before the answer sends one request', (tester) async {
    final answer = Completer<http.Response>();
    respond = (_) => answer.future;
    await onPage(tester, () async {
      final change = tile(tester, excluded).onChanged;
      change?.call(true);
      change?.call(false);
      await tester.pump();
      expect(tile(tester, excluded).onChanged, isNull);
      expect(tile(tester, oneTime).onChanged, isNull);
      expect(spinnerIn<SwitchListTile>(_strings.exclude), findsOneWidget);
      expect(find.byType(BusySpinner), findsOneWidget);

      answer.complete(jsonResponse(_answer(excluded: true)));
      await tester.pumpAndSettle();
      expect(patches(), hasLength(1));
      expect(tile(tester, oneTime).onChanged, isNotNull);
    });
  });

  group('while a switch is saved', () {
    late Completer<http.Response> answer;

    void holdBack({Object others = const <String, Object>{}}) {
      respond = (request) {
        if (request.method != 'PATCH') return jsonResponse(others);
        answer = Completer<http.Response>();
        return answer.future;
      };
    }

    setUp(holdBack);

    Future<void> finish(WidgetTester tester) async {
      answer.complete(jsonResponse(_answer(excluded: true)));
      await tester.pumpAndSettle();
    }

    final save = find.byType(FloatingActionButton);
    final delete = find.widgetWithIcon(IconButton, Icons.delete_outline);

    testWidgets('the page is neither saved nor deleted, and both work afterwards', (tester) async {
      await onPage(tester, () async {
        await tester.enterText(nameField, 'Baker');
        await tester.pump();
        final saveBefore = tester.widget<FloatingActionButton>(save).onPressed;
        final deleteBefore = tester.widget<IconButton>(delete).onPressed;
        await tester.tap(find.byKey(excluded));
        saveBefore?.call();
        deleteBefore?.call();
        await tester.pump();

        expect(tester.widget<FloatingActionButton>(save).onPressed, isNull);
        expect(tester.widget<IconButton>(delete).onPressed, isNull);
        expect(find.byType(AlertDialog), findsNothing);
        expect(sent(), [
          {'excluded': true},
        ]);

        await finish(tester);
        expect(tester.widget<IconButton>(delete).onPressed, isNotNull);
        expect(find.text('Baker'), findsOneWidget);

        respond = (_) => jsonResponse(transactionJson(name: 'Baker', excluded: true));
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(sent().last, {
          'transaction': {'name': 'Baker'},
        });
        expect(page, findsNothing);
      });
    });

    testWidgets('it is neither split, matched nor merged', (tester) async {
      recordMeta({...manualOrigin, 'kind': 'standard', 'pending': true, 'transfer_hint': true});
      SureButton button(String label) =>
          tester.widget<SureButton>(find.widgetWithText(SureButton, label));
      const labels = ['Match transfer', 'Not a transfer', 'Find the booking'];
      await onPage(tester, () async {
        await toggleMore(tester);
        for (final label in labels) {
          expect(button(label).onPressed, isNotNull, reason: label);
        }
        await tester.tap(find.byKey(excluded));
        await tester.pump();

        for (final label in labels) {
          expect(button(label).onPressed, isNull, reason: label);
        }
        await tester.tap(find.widgetWithText(SureButton, 'Split transaction'));
        await tester.pump();
        expect(find.text(_strings.unsavedEdits), findsOneWidget);
        expect(patches(), hasLength(1));
        await finish(tester);
      });
    });

    testWidgets('its transfer is neither edited nor removed', (tester) async {
      recordMeta({
        ...manualOrigin,
        'kind': 'funds_movement',
        'transfer': {'id': 't1', 'status': 'confirmed'},
      });
      holdBack(others: transferDetailsJson(id: 't1'));
      await onPage(tester, () async {
        final buttons = find.descendant(
          of: find.byType(TransferDetailsSection),
          matching: find.byType(SureButton),
        );
        Iterable<bool> areEnabled() =>
            tester.widgetList<SureButton>(buttons).map((button) => button.onPressed != null);
        expect(areEnabled(), [true, true]);

        await tester.tap(find.byKey(excluded));
        await tester.pump();
        expect(areEnabled(), [false, false]);

        await finish(tester);
        expect(areEnabled(), [true, true]);
      });
    });
  });

  testWidgets('budgets follow a change a sync had not told the page about', (tester) async {
    respond = (_) => jsonResponse(_answer());
    final revisionBefore = categoryRevision.value;
    await onPage(tester, transaction: cachedTransaction(excluded: false), () async {
      // Excluded on the web since the page was opened
      recordMeta({...manualOrigin, 'kind': 'standard', 'excluded': true});
      tester.element(page).markNeedsBuild();
      await tester.pump();

      tile(tester, excluded).onChanged?.call(false);
      await tester.pumpAndSettle();

      expect(sent(), [
        {'excluded': false},
      ]);
      expect(categoryRevision.value, revisionBefore + 1);
      // For the home screen widgets
      expect(requests.map((request) => request.url.path), contains('/api/v1/budgets'));
    });
  });

  testWidgets('nothing can be switched while the page saves', (tester) async {
    final answer = Completer<http.Response>();
    respond = (_) => answer.future;
    await onPage(tester, () async {
      await tester.enterText(nameField, 'Baker');
      await tester.pump();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pump();

      expect(tile(tester, excluded).onChanged, isNull);
      answer.complete(jsonResponse(_answer()));
      await tester.pumpAndSettle();
    });
  });

  for (final (description, status, message) in [
    ('succeeds', 200, null),
    ('fails', 403, 'This account is shared with you'),
  ]) {
    testWidgets('leaving while the change $description closes nothing else', (tester) async {
      final answer = Completer<http.Response>();
      respond = (_) => answer.future;
      await onPage(tester, () async {
        await tester.tap(find.byKey(excluded));
        await tester.pump();
        await tester.pageBack();
        // The page is still mounted while it closes
        await tester.pump(const Duration(milliseconds: 50));

        answer.complete(
          jsonResponse(status == 200 ? _answer(excluded: true) : {'error': 'forbidden'}, status),
        );
        await tester.pumpAndSettle();

        expect(page, findsNothing);
        expect(find.text('List'), findsOneWidget);
        expect(find.byType(SnackBar), message == null ? findsNothing : findsOneWidget);
        if (message != null) expect(find.textContaining(message), findsOneWidget);
        expect(TransactionMetaStore.instance.get('tx').excluded, status == 200);
      });
    });
  }

  group('a lost answer', () {
    for (final (description, lose) in <(String, http.Response Function())>[
      ('no answer', () => throw http.ClientException('reset')),
      ('a gateway error', () => http.Response('Bad gateway', 502)),
      ('an unreadable answer', () => http.Response('<html>', 200)),
    ]) {
      testWidgets('counts as saved when the server has the change: $description', (tester) async {
        respond = (request) =>
            request.method == 'PATCH' ? lose() : jsonResponse(_answer(excluded: true));
        await onPage(tester, () async {
          await tester.tap(find.byKey(excluded));
          await tester.pumpAndSettle();

          expect(isOn(tester, excluded), isTrue);
          expect(find.text(_strings.switchUnconfirmed), findsNothing);
          expect(TransactionMetaStore.instance.get('tx').excluded, isTrue);
        });
      });
    }

    testWidgets('shows what the server has when the change is missing there', (tester) async {
      respond = (request) => request.method == 'PATCH'
          ? throw http.ClientException('reset')
          : jsonResponse(_answer(kind: 'one_time'));
      await onPage(tester, () async {
        await tester.tap(find.byKey(excluded));
        await tester.pumpAndSettle();

        expect(isOn(tester, excluded), isFalse);
        expect(isOn(tester, oneTime), isTrue);
        expect(find.text(_strings.switchUnconfirmed), findsOneWidget);
      });
    });

    testWidgets('can be repeated when the server cannot be asked either', (tester) async {
      respond = (_) => throw http.ClientException('reset');
      final revisionBefore = categoryRevision.value;
      await onPage(tester, () async {
        await tester.tap(find.byKey(excluded));
        await tester.pumpAndSettle();
        expect(isOn(tester, excluded), isFalse);
        expect(find.text(_strings.switchUnconfirmed), findsOneWidget);
        expect(calls, ['sync transactions']);
        expect(categoryRevision.value, revisionBefore + 1);

        respond = (_) => jsonResponse(_answer(excluded: true));
        await tester.tap(find.byKey(excluded));
        await tester.pumpAndSettle();
        expect(isOn(tester, excluded), isTrue);
        expect(find.text(_strings.switchUnconfirmed), findsNothing);
        expect(sent(), [
          {'excluded': true},
          {'excluded': true},
        ]);
      });
    });
  });

  for (final (description, status, body, message, reloads) in [
    ('limited rights', 403, {'error': 'forbidden'}, 'shared with you with limited rights', false),
    ('an ended session', 401, {'error': 'unauthorized'}, 'Session expired', false),
    ('a deleted transaction', 404, {'error': 'not_found'}, 'no longer exists', true),
    (
      'one deleted during the request',
      404,
      {'error': 'record_not_found'},
      'no longer exists',
      true,
    ),
    (
      'a server without the endpoint',
      404,
      {'status': 404, 'error': 'Not Found'},
      'cannot change this from the app yet',
      true,
    ),
    ('a split made meanwhile', 422, {'error': 'split_parent'}, 'has been split', true),
    ('a part of a split', 422, {'error': 'split_child'}, 'A part of a split', true),
  ]) {
    testWidgets('$description is explained and switches back', (tester) async {
      respond = (_) => jsonResponse(body, status);
      await onPage(tester, () async {
        await tester.tap(find.byKey(excluded));
        await tester.pumpAndSettle();

        expect(find.textContaining(message), findsOneWidget);
        expect(isOn(tester, excluded), isFalse);
        expect(tile(tester, excluded).onChanged, isNotNull);
        expect(requests, hasLength(1));
        expect(calls, reloads ? ['sync transactions'] : isEmpty);
      });
    });
  }

  testWidgets('offline or signed out nothing is sent', (tester) async {
    await onPage(tester, () async {
      connectivity.isOnline = false;
      await tester.tap(find.byKey(excluded));
      await tester.pumpAndSettle();
      expect(find.text(_strings.offline), findsOneWidget);

      connectivity.isOnline = true;
      auth.token = null;
      await tester.tap(find.byKey(excluded));
      await tester.pumpAndSettle();
      expect(find.text(_strings.signInAgain), findsOneWidget);
      expect(find.text(_strings.offline), findsNothing);

      expect(isOn(tester, excluded), isFalse);
      expect(requests, isEmpty);
    });
  });

  group('one side of a transfer', () {
    setUp(() {
      recordMeta({
        ...manualOrigin,
        'kind': 'cc_payment',
        'transfer': {'id': 't1', 'status': 'confirmed'},
      });
      respond = (_) => jsonResponse(_answer(kind: 'one_time'));
    });

    testWidgets('asks before it loses its kind', (tester) async {
      await onPage(tester, () async {
        await tester.tap(find.byKey(oneTime));
        await tester.pumpAndSettle();
        expect(find.text(_strings.oneTimeTransferWarning), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(patches(), isEmpty);
        expect(isOn(tester, oneTime), isFalse);

        await tester.tap(find.byKey(oneTime));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_strings.markAsOneTime));
        await tester.pumpAndSettle();
        expect(sent(), [
          {'one_time': true},
        ]);
        expect(isOn(tester, oneTime), isTrue);
      });
    });

    testWidgets('is excluded without asking', (tester) async {
      respond = (_) => jsonResponse(_answer(kind: 'cc_payment', excluded: true));
      await onPage(tester, () async {
        await tester.tap(find.byKey(excluded));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(isOn(tester, excluded), isTrue);
      });
    });
  });

  testWidgets('a split transaction can only be one-time', (tester) async {
    recordMeta({...manualOrigin, 'kind': 'standard', 'excluded': true, 'split_parent': true});
    respond = (_) => jsonResponse({'error': 'boom'}, 500);
    await onPage(tester, transaction: cachedTransaction(splitParent: true), () async {
      expect(find.byKey(excluded), findsNothing);
      expect(find.byKey(oneTime), findsOneWidget);
    });
  });

  testWidgets('a part of a split can only be excluded, which the split editor then knows',
      (tester) async {
    Map<String, Object?> splitJson({required bool isExcluded}) => {
          'transaction_id': 'parent',
          'amount_decimal': '30.0',
          'currency': 'EUR',
          'children': [
            {..._answer(excluded: isExcluded), 'split_child': true},
          ],
        };
    splits.remember(TransactionSplit.fromJson(splitJson(isExcluded: false)));
    respond = (request) {
      final isSplit = request.url.path.endsWith('/split');
      final isExcluded = patches().isNotEmpty;
      return jsonResponse(isSplit ? splitJson(isExcluded: isExcluded) : _answer(excluded: true));
    };
    await onPage(tester, () async {
      expect(find.byKey(oneTime), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(splits.splitFor('tx')?.children.first.excluded, isFalse);

      await tester.tap(find.byKey(excluded));
      await tester.pumpAndSettle();

      expect(isOn(tester, excluded), isTrue);
      expect(splits.splitFor('tx')?.children.first.excluded, isTrue);
    });
  });

  testWidgets('offers nothing for a transaction it knows too little about', (tester) async {
    recordMeta(manualOrigin);
    await onPage(tester, () async {
      expect(find.byKey(excluded), findsNothing);
      expect(find.byKey(oneTime), findsNothing);
    });
  });
}
