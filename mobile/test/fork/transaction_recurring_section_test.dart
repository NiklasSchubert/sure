import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/recurring_service.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/fork/transaction_recurring_section.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_button.dart';

import '../support/taps.dart';

void main() {
  OfflineTransaction transaction(String id) {
    return OfflineTransaction(
      id: id,
      localId: 'local-$id',
      accountId: 'checking',
      name: 'Gym',
      date: '2026-11-15',
      amount: '€30.00',
      currency: 'EUR',
      nature: 'expense',
      syncStatus: SyncStatus.synced,
    );
  }

  SureButton button(WidgetTester tester) =>
      tester.widget<SureButton>(find.byType(SureButton));

  Future<List<http.Request>> pumpSection(
    WidgetTester tester, {
    required OfflineTransaction transaction,
    required int status,
    bool enabled = true,
  }) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(jsonEncode({'error': 'conflict'}), status);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: SureTheme.light,
        home: Scaffold(
          body: TransactionRecurringSection(
            transaction: transaction,
            enabled: enabled,
            service: RecurringService(client: client),
            accessTokenLoader: () async => 'token',
          ),
        ),
      ),
    );
    return requests;
  }

  testWidgets('marks the transaction and then reads as recurring', (
    tester,
  ) async {
    final requests = await pumpSection(
      tester,
      transaction: transaction('tx-1'),
      status: 201,
    );

    await tapControl(tester, find.text('Mark as recurring'));
    await tester.pumpAndSettle();

    expect(requests.map((r) => r.url.path), [
      '/api/v1/transactions/tx-1/mark_as_recurring',
    ]);
    expect(find.text('Marked as recurring'), findsOneWidget);
    expect(button(tester).label, 'Already recurring');
    expect(button(tester).onPressed, isNull);
  });

  testWidgets('stays in place but cannot be used while disabled', (tester) async {
    await pumpSection(
      tester,
      transaction: transaction('tx-1'),
      status: 201,
      enabled: false,
    );

    expect(button(tester).label, 'Mark as recurring');
    expect(button(tester).onPressed, isNull);
  });

  testWidgets('a series that already covers it disables the button', (
    tester,
  ) async {
    final requests = await pumpSection(
      tester,
      transaction: transaction('tx-1'),
      status: 409,
    );

    await tapControl(tester, find.text('Mark as recurring'));
    await tester.pumpAndSettle();

    expect(requests, hasLength(1));
    expect(button(tester).label, 'Already recurring');
    expect(button(tester).onPressed, isNull);
  });

  testWidgets('a failure leaves the button enabled', (tester) async {
    await pumpSection(tester, transaction: transaction('tx-1'), status: 500);

    await tapControl(tester, find.text('Mark as recurring'));
    await tester.pumpAndSettle();

    expect(find.text('Could not mark as recurring'), findsOneWidget);
    expect(button(tester).label, 'Mark as recurring');
    expect(button(tester).onPressed, isNotNull);
  });

  testWidgets('transfers have no recurring setting', (tester) async {
    TransactionMetaStore.instance.record({
      'id': 'transfer-1',
      'kind': 'funds_movement',
    });

    await pumpSection(
      tester,
      transaction: transaction('transfer-1'),
      status: 201,
    );

    expect(find.text('Recurring transaction'), findsNothing);
  });
}
