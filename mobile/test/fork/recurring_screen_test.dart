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
import 'package:sure_mobile/fork/list_page_parts.dart';
import 'package:sure_mobile/fork/recurring_cache.dart';
import 'package:sure_mobile/fork/recurring_screen.dart';
import 'package:sure_mobile/fork/recurring_service.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/feedback.dart';
import '../support/messages.dart';
import '../support/refused_connection.dart';

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

class _NoCategoriesProvider extends CategoriesProvider {
  @override
  Future<void> fetchCategories({required String accessToken}) async {}
}

void main() {
  late Object refused;
  setUpAll(() async => refused = await refusedConnection());

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Map<String, dynamic> seriesJson(
    String id, {
    required String name,
    required String next,
    String status = 'active',
    int cents = 1299,
    bool autopay = false,
  }) {
    return {
      'id': id,
      'name': name,
      'amount': '€${(cents / 100).toStringAsFixed(2)}',
      'amount_cents': cents,
      'currency': 'EUR',
      'next_expected_date': next,
      'status': status,
      'bill_type': cents < 0 ? 'income' : 'bill',
      'autopay': autopay,
      'account': {'id': 'a1', 'name': 'Checking'},
      'merchant': null,
    };
  }

  final serverList = [
    seriesJson('r1', name: 'Gym', next: '2026-11-28', cents: 3000),
    seriesJson('r2', name: 'Netflix', next: '2026-12-04', autopay: true),
    seriesJson('r3', name: 'Insurance', next: '2027-02-01', cents: 50000),
    seriesJson('r4', name: 'Salary', next: '2026-12-20', cents: -300000),
    seriesJson('r5', name: 'Old magazine', next: '2026-12-10', status: 'inactive'),
    seriesJson('r6', name: 'Maybe', next: '2026-12-10', status: 'suggested'),
  ];

  MockClient serverClient({void Function(http.Request)? onPatch}) {
    var current = [...serverList];
    return MockClient((request) async {
      if (request.method == 'PATCH') {
        onPatch?.call(request);
        final status = (jsonDecode(request.body) as Map)['recurring_transaction']['status'];
        final id = request.url.pathSegments.last;
        final updated = {...current.firstWhere((s) => s['id'] == id), 'status': status};
        current = [for (final s in current) s['id'] == id ? updated : s];
        return http.Response(jsonEncode(updated), 200, headers: _jsonHeaders);
      }
      return http.Response(
        jsonEncode({
          'recurring_transactions': current,
          'pagination': {'page': 1, 'total_pages': 1},
        }),
        200,
        headers: _jsonHeaders,
      );
    });
  }

  Future<void> pumpScreen(WidgetTester tester, http.Client client) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
          ChangeNotifierProvider(create: (_) => AccountsProvider()),
          ChangeNotifierProvider<CategoriesProvider>(create: (_) => _NoCategoriesProvider()),
          ChangeNotifierProvider(
            create: (_) => BankSyncController(
              service: BankSyncService(),
              accessToken: () async => null,
              refreshData: () async {},
              isOnline: () => false,
            ),
          ),
          ChangeNotifierProvider(create: (_) => SurePullClock(SyncService())),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RecurringScreen(
            service: RecurringService(client: client),
            cache: RecurringCache(),
            accessTokenLoader: () async => 'token',
            clock: () => DateTime(2026, 12, 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  http.Response listAnswer() =>
      http.Response(jsonEncode({'recurring_transactions': serverList}), 200, headers: _jsonHeaders);

  testWidgets('groups active series and sums what is due in 30 days', (tester) async {
    await pumpScreen(tester, serverClient());

    expect(find.text('Overdue'), findsOneWidget);
    expect(find.text('Next 7 days'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    expect(find.text('Gym'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('Insurance'), findsOneWidget);
    expect(find.text('Maybe'), findsNothing);
    expect(find.text('Paused (1)'), findsOneWidget);
    expect(find.text('Old magazine'), findsNothing);

    // Gym 30.00 + Netflix 12.99; salary is income, insurance is too far out
    expect(find.text('€42.99'), findsOneWidget);
  });

  testWidgets('shows forints and dinars at the scale the server sends', (tester) async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'recurring_transactions': [
            {...seriesJson('h', name: 'Rezsi', next: '2026-12-04', cents: 12500), 'currency': 'HUF'},
            {...seriesJson('d', name: 'Struja', next: '2026-12-04', cents: 150050), 'currency': 'RSD'},
          ],
          'pagination': {'page': 1, 'total_pages': 1},
        }),
        200,
        headers: _jsonHeaders,
      ),
    );
    await pumpScreen(tester, client);

    // Each once in the header and once in its row
    expect(find.textContaining('12,500'), findsNWidgets(2));
    expect(find.textContaining('12,500.'), findsNothing);
    expect(find.textContaining('1,500.50'), findsNWidgets(2));
  });

  group('detection', () {
    late bool isEnabled;
    late List<String> writes;
    late http.Response Function()? answer;

    setUp(() {
      isEnabled = true;
      writes = [];
      answer = null;
    });

    http.Response json(Object body, [int status = 200]) =>
        http.Response(jsonEncode(body), status, headers: _jsonHeaders);

    late final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method != 'GET') {
        writes.add('${request.method} $path ${request.body}'.trim());
        final own = answer?.call();
        if (own != null) return own;
      }
      if (request.method == 'PATCH') isEnabled = (jsonDecode(request.body) as Map)['enabled'] as bool;
      if (path.endsWith('/identify')) return json({'identified_count': 2});
      if (path.endsWith('/cleanup')) return json({'cleaned_up_count': 1});
      return path.endsWith('/recurring_detection') ? json({'enabled': isEnabled}) : listAnswer();
    });

    Future<void> choose(WidgetTester tester, String entry) async {
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(entry));
      await tester.pumpAndSettle();
    }

    bool canAdd(WidgetTester tester) => tester
        .widget<PopupMenuButton<bool>>(find.byWidgetPredicate((w) => w is PopupMenuButton<bool>))
        .enabled;

    testWidgets('looks for patterns and says where suggestions are confirmed', (tester) async {
      await pumpScreen(tester, client);
      await choose(tester, 'Identify patterns');

      expect(writes, ['POST /api/v1/recurring_detection/identify']);
      expectPlainMessage(
        tester,
        'Identified 2 recurring transaction patterns. Confirm new suggestions under More → Bills.',
      );
    });

    testWidgets('pauses stale entries', (tester) async {
      await pumpScreen(tester, client);
      await choose(tester, 'Pause stale entries');

      expect(writes, ['POST /api/v1/recurring_detection/cleanup']);
      expectPlainMessage(tester, 'Paused 1 stale entry');
    });

    testWidgets('is switched off and on again', (tester) async {
      await pumpScreen(tester, client);
      final notice = find.textContaining('Recurring transactions are switched off');
      expect(notice, findsNothing);
      expect(canAdd(tester), isTrue);

      await choose(tester, 'Disable recurring transactions');
      expect(writes, ['PATCH /api/v1/recurring_detection {"enabled":false}']);
      expect(notice, findsOneWidget);
      expect(canAdd(tester), isFalse);

      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      expect(find.text('Identify patterns'), findsNothing);
      await tester.tap(find.text('Enable recurring transactions'));
      await tester.pumpAndSettle();
      expect(writes.last, 'PATCH /api/v1/recurring_detection {"enabled":true}');
      expect(notice, findsNothing);
      expect(canAdd(tester), isTrue);
    });

    testWidgets('says why it did not run', (tester) async {
      answer = () => json({'error': 'already_running', 'message': 'Already running'}, 409);
      await pumpScreen(tester, client);
      await choose(tester, 'Identify patterns');

      expectErrorMessage(tester, 'Already running');
    });

    testWidgets('is not offered by an older server', (tester) async {
      await pumpScreen(tester, serverClient());

      expect(find.text('Netflix'), findsOneWidget);
      expect(find.byTooltip('More actions'), findsNothing);
      expect(canAdd(tester), isTrue);
    });
  });

  testWidgets('pauses and resumes a series', (tester) async {
    final sentStatuses = <String>[];
    await pumpScreen(
      tester,
      serverClient(
        onPatch: (request) => sentStatuses.add(
          (jsonDecode(request.body) as Map)['recurring_transaction']['status'] as String,
        ),
      ),
    );

    await tester.tap(find.descendant(
      of: find.ancestor(of: find.text('Netflix'), matching: find.byType(ListTile)),
      matching: find.byIcon(Icons.more_vert),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();

    expect(find.text('Netflix'), findsNothing);
    expect(find.text('Paused (2)'), findsOneWidget);

    await tester.tap(find.text('Paused (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.ancestor(of: find.text('Netflix'), matching: find.byType(ListTile)),
      matching: find.byIcon(Icons.more_vert),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();

    expect(sentStatuses, ['inactive', 'active']);
    expect(find.text('Paused (1)'), findsOneWidget);
  });

  group('while a pause is on its way', () {
    late Completer<http.Response> answer;

    Future<void> pauseGym(WidgetTester tester) async {
      answer = Completer();
      var patches = 0;
      await pumpScreen(
        tester,
        MockClient((request) {
          if (request.method == 'GET') return Future.value(listAnswer());
          patches++;
          expect(patches, 1);
          return answer.future;
        }),
      );
      await tester.tap(find.descendant(
        of: find.widgetWithText(ListTile, 'Gym'),
        matching: find.byTooltip('Show menu'),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pause'));
      await pumpAnimations(tester);
    }

    testWidgets('its row shows that, and the list what became of it', (tester) async {
      await pauseGym(tester);
      expect(spinnerIn<ListTile>('Gym'), findsOneWidget);
      expect(find.byType(BusySpinner), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      answer.complete(http.Response('{"error":"unprocessable_entity"}', 422));
      await tester.pumpAndSettle();
      expect(find.byType(BusySpinner), findsNothing);
      expect(find.text('Could not update the recurring transaction'), findsOneWidget);
    });

    testWidgets('the user can leave and is told when it failed', (tester) async {
      await pauseGym(tester);
      await leaveScreen(tester);
      answer.complete(http.Response('{"error":"unprocessable_entity"}', 422));
      await tester.pumpAndSettle();
      expect(find.text('Could not update the recurring transaction'), findsOneWidget);
    });
  });

  testWidgets('a failed first load is no empty list and can be tried again', (tester) async {
    Future<http.Response> Function(http.Request request) answer =
        (_) async => http.Response('{}', 500);
    await pumpScreen(tester, MockClient((request) => answer(request)));
    expect(find.text('Nothing due'), findsNothing);
    expect(find.widgetWithText(PageMessage, 'Could not load recurring transactions'), findsOneWidget);

    answer = (_) async => throw http.ClientException('offline');
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(
      find.text('You are offline and no recurring transactions have been loaded yet'),
      findsOneWidget,
    );

    final list = Completer<http.Response>();
    answer = (_) => list.future;
    await tester.tap(find.text('Try Again'));
    await tester.pump();
    expect(spinnerIn<OutlinedButton>('Try Again'), findsOneWidget);
    list.complete(listAnswer());
    await tester.pumpAndSettle();
    expect(find.text('Gym'), findsOneWidget);
  });

  testWidgets('opens offline from the last loaded list with actions disabled', (tester) async {
    await pumpScreen(tester, serverClient());

    await tester.pumpWidget(const SizedBox());

    final offline = MockClient((_) async => throw http.ClientException('offline'));
    await pumpScreen(tester, offline);

    expect(find.text('Offline, showing the last loaded list'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);

    final menus = tester.widgetList<PopupMenuButton<dynamic>>(
      find.byWidgetPredicate((w) => w is PopupMenuButton),
    );
    expect(menus.every((menu) => !menu.enabled), isTrue);

    await tester.tap(find.text('Netflix'));
    await tester.pumpAndSettle();
    expect(find.text('Edit bill'), findsNothing);
  });

  group('with a server that can edit bills', () {
    // Netflix as the list shows it, plus what only its form needs
    final netflix = {
      ...serverList[1],
      'expected_day_of_month': 4,
      'recurrence_rules': <Object>[],
      'display_name': 'Netflix',
      'amount_decimal': '12.99',
      'next_due_date': '2026-12-04',
      'frequency_preset': 'monthly',
      'frequency_day_of_month': 4,
    };
    late List<String> writes;
    setUp(() => writes = []);

    MockClient billClient() {
      return MockClient((request) async {
        if (request.url.path == '/api/v1/recurring_transactions') {
          return http.Response(
            jsonEncode({
              'recurring_transactions': [netflix],
              'pagination': {'page': 1, 'total_pages': 1},
            }),
            200,
            headers: _jsonHeaders,
          );
        }
        if (request.method == 'GET') {
          return http.Response(jsonEncode(netflix), 200, headers: _jsonHeaders);
        }

        writes.add('${request.method} ${request.url.path}');
        if (request.method == 'DELETE') return http.Response('{}', 200, headers: _jsonHeaders);
        final fields = (jsonDecode(request.body) as Map)['declared_bill'] as Map;
        final isNew = request.method == 'POST';
        final saved = {...netflix, 'name': fields['name'], if (isNew) 'id': 'r9'};
        return http.Response(jsonEncode(saved), isNew ? 201 : 200, headers: _jsonHeaders);
      });
    }

    Future<List<Object?>> cachedNames() async =>
        [for (final series in await RecurringCache().load() ?? const []) series['name']];

    testWidgets('shows the schedule and updates list and cache after an edit', (tester) async {
      await pumpScreen(tester, billClient());
      expect(find.text('Monthly on the 4th'), findsOneWidget);

      await tester.tap(find.text('Netflix'));
      await tester.pumpAndSettle();
      expect(find.text('Edit bill'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Films');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(writes, ['PATCH /api/v1/declared_bills/r2']);
      expect(find.text('Films'), findsOneWidget);
      expect(find.text('Netflix'), findsNothing);
      expect(await cachedNames(), ['Films']);
    });

    testWidgets('adds a new bill to list and cache', (tester) async {
      await pumpScreen(tester, billClient());

      await tester.tap(find.byTooltip('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New bill'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Rent');
      await tester.enterText(find.widgetWithText(TextField, 'Amount'), '950');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(writes, ['POST /api/v1/declared_bills']);
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Netflix'), findsOneWidget);
      expect(await cachedNames(), ['Netflix', 'Rent']);
    });

    group('a load older than a local change', () {
      late List<Completer<http.Response>> loads;
      late List<Object> onServer;
      setUp(() {
        loads = [];
        onServer = [netflix];
      });

      http.Response list(List<Object> series) => http.Response(
            jsonEncode({
              'recurring_transactions': series,
              'pagination': {'page': 1, 'total_pages': 1},
            }),
            200,
            headers: _jsonHeaders,
          );

      // Loads after the first wait until the test answers them
      http.Client slowLoads(http.Response Function(http.Request) onWrite) {
        var isFirstLoad = true;
        return MockClient((request) async {
          if (request.method != 'GET') return onWrite(request);
          if (request.url.path != '/api/v1/recurring_transactions') {
            return http.Response(jsonEncode(netflix), 200, headers: _jsonHeaders);
          }
          if (isFirstLoad) {
            isFirstLoad = false;
            return list(onServer);
          }
          loads.add(Completer());
          return loads.last.future;
        });
      }

      Future<void> startRefresh(WidgetTester tester) async {
        tester.state<RefreshIndicatorState>(find.byType(RefreshIndicator)).show();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(loads, hasLength(1));
      }

      Future<void> settle(WidgetTester tester) async {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      testWidgets('does not undo a save and loads again', (tester) async {
        final films = {...netflix, 'name': 'Films'};
        await pumpScreen(
          tester,
          slowLoads((_) => http.Response(jsonEncode(films), 200, headers: _jsonHeaders)),
        );
        await startRefresh(tester);

        await tester.tap(find.text('Netflix'));
        await settle(tester);
        await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Films');
        await tester.tap(find.text('Save'));
        await settle(tester);
        expect(find.text('Films'), findsOneWidget);

        loads.first.complete(list([netflix]));
        await settle(tester);
        expect(find.text('Films'), findsOneWidget);
        expect(await cachedNames(), ['Films']);
        expect(loads, hasLength(2));

        final rent = {...netflix, 'id': 'r9', 'name': 'Rent'};
        loads.last.complete(list([films, rent]));
        await tester.pumpAndSettle();
        expect(find.text('Rent'), findsOneWidget);
        expect(await cachedNames(), ['Films', 'Rent']);
      });

      testWidgets('does not bring a deleted series back', (tester) async {
        await pumpScreen(
          tester,
          slowLoads((_) => http.Response('{}', 200, headers: _jsonHeaders)),
        );
        await startRefresh(tester);

        await tester.tap(find.byIcon(Icons.more_vert));
        await settle(tester);
        await tester.tap(find.text('Delete'));
        await settle(tester);
        await tester.tap(find.widgetWithText(TextButton, 'Delete'));
        await settle(tester);

        loads.first.complete(list([netflix]));
        await settle(tester);
        expect(find.text('Netflix'), findsNothing);
        expect(await cachedNames(), isEmpty);

        loads.last.complete(list([]));
        await tester.pumpAndSettle();
      });
    });

    testWidgets('a pause whose answer got lost still shows', (tester) async {
      var current = {...netflix};
      final client = MockClient((request) async {
        if (request.method == 'PATCH') {
          current = {...netflix, 'status': 'inactive'};
          return http.Response('', 504);
        }
        return http.Response(
          jsonEncode({
            'recurring_transactions': [current],
            'pagination': {'page': 1, 'total_pages': 1},
          }),
          200,
          headers: _jsonHeaders,
        );
      });
      await pumpScreen(tester, client);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pause'));
      await tester.pumpAndSettle();

      expect(find.text('Could not update the recurring transaction'), findsOneWidget);
      expect(find.text('Paused (1)'), findsOneWidget);
    });

    testWidgets('can be tried again while the server is off', (tester) async {
      final client = MockClient((request) async {
        if (request.method == 'PATCH') throw refused;
        return http.Response(
          jsonEncode({
            'recurring_transactions': [netflix],
            'pagination': {'page': 1, 'total_pages': 1},
          }),
          200,
          headers: _jsonHeaders,
        );
      });
      await pumpScreen(tester, client);
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pause'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Nothing was saved'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('Pause').hitTestable(), findsOneWidget);
    });

    testWidgets('closing the form after a lost answer loads the list again', (tester) async {
      var current = {...netflix};
      final client = MockClient((request) async {
        if (request.method == 'PATCH') {
          current = {...netflix, 'name': 'Films'};
          throw http.ClientException('offline');
        }
        final isList = request.url.path == '/api/v1/recurring_transactions';
        final body = isList
            ? {
                'recurring_transactions': [current],
                'pagination': {'page': 1, 'total_pages': 1},
              }
            : current;
        return http.Response(jsonEncode(body), 200, headers: _jsonHeaders);
      });
      await pumpScreen(tester, client);

      await tester.tap(find.text('Netflix'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Films');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      expect(find.text('Films'), findsOneWidget);
      expect(find.text('Netflix'), findsNothing);
      expect(await cachedNames(), ['Films']);
    });

    testWidgets('the row menu edits and deletes', (tester) async {
      await pumpScreen(tester, billClient());

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Edit bill'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(writes, ['DELETE /api/v1/declared_bills/r2']);
      expect(find.text('Netflix'), findsNothing);
      expect(await cachedNames(), isEmpty);
    });
  });
}
