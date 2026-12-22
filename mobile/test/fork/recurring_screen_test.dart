import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/recurring_cache.dart';
import 'package:sure_mobile/fork/recurring_screen.dart';
import 'package:sure_mobile/fork/recurring_service.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

void main() {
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
      ChangeNotifierProvider<PrivacyProvider>(
        create: (_) => PrivacyProvider(initialHidden: false),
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
  });
}
