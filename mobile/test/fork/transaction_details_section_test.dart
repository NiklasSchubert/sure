import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';
import 'package:sure_mobile/fork/transaction_details_section.dart';
import 'package:sure_mobile/fork/transaction_details_service.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/messages.dart';
import '../support/transaction_edit_fixtures.dart';
import 'support/transfer_fixtures.dart';

Map<String, Object?> _details({
  bool canUpdate = true,
  bool isProtected = false,
  bool takesLabel = false,
  String? label,
}) =>
    {
      'can_update': canUpdate,
      'protected_from_sync': isProtected,
      'locked_fields': isProtected ? ['category_id', 'notes'] : <String>[],
      'takes_activity_label': takesLabel,
      'investment_activity_label': label,
      'activity_labels': ['Buy', 'Dividend', 'Sweep In'],
    };

void main() {
  const path = '/api/v1/transactions/tx/details';
  final unlockButton = find.text('Allow sync to update');

  late http.Response details;
  late FutureOr<http.Response> Function(http.Request request) onWrite;
  late List<http.Request> writes;
  late List<bool> saving;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    writes = [];
    saving = [];
  });

  Future<void> pumpSection(WidgetTester tester) async {
    final client = MockClient((request) async {
      if (request.method == 'GET') return details;
      writes.add(request);
      return onWrite(request);
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: FakeAuthProvider()),
          ChangeNotifierProvider<TransactionsProvider>.value(value: FakeTransactionsProvider([])),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: TransactionDetailsSection(
              transaction: cachedTransaction(),
              isSaving: false,
              onSavingChanged: saving.add,
              service: TransactionDetailsService(client: client),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> confirmUnlock(WidgetTester tester, String answer) async {
    await tester.tap(unlockButton);
    await tester.pumpAndSettle();
    expect(find.text('Your changes may be overwritten on the next sync.'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(answer)));
    await tester.pumpAndSettle();
  }

  testWidgets('lifts the protection after a question', (tester) async {
    details = jsonResponse(_details(isProtected: true));
    onWrite = (_) => jsonResponse(_details());
    await pumpSection(tester);
    expect(find.text('Locked fields: Category, Notes'), findsOneWidget);

    await confirmUnlock(tester, 'Cancel');
    expect(writes, isEmpty);

    await confirmUnlock(tester, 'Allow sync to update');
    expect('${writes.single.method} ${writes.single.url.path}', 'POST $path/unlock');
    expect(find.text('Protected from sync'), findsNothing);
    expectPlainMessage(tester, 'The next sync may update this transaction');
    expect(saving, [true, false]);
  });

  testWidgets('stays protected when the server refuses', (tester) async {
    details = jsonResponse(_details(isProtected: true));
    onWrite = (_) => jsonResponse({'error': 'forbidden'}, 403);
    await pumpSection(tester);

    await confirmUnlock(tester, 'Allow sync to update');

    expectErrorMessage(tester, 'This account is shared with you with limited rights, so you cannot make this change');
    expect(find.text('Protected from sync'), findsOneWidget);
    expect(saving, [true, false]);
  });

  testWidgets('sets the activity and reloads the budgets', (tester) async {
    final revision = categoryRevision.value;
    details = jsonResponse(_details(takesLabel: true, label: 'Buy'));
    onWrite = (_) => jsonResponse(_details(takesLabel: true, label: 'Dividend'));
    await pumpSection(tester);
    expect(find.text('Buy'), findsOneWidget);

    await tester.tap(find.byType(DropdownButton<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dividend').last);
    await tester.pumpAndSettle();

    expect('${writes.single.method} ${writes.single.url.path}', 'PATCH $path');
    expect(jsonDecode(writes.single.body), {'investment_activity_label': 'Dividend'});
    expect(find.text('Dividend'), findsOneWidget);
    expect(find.text('Buy'), findsNothing);
    expect(categoryRevision.value, revision + 1);
    expectPlainMessage(tester, 'Activity type saved');
  });

  testWidgets('only shows both to someone who cannot change the account', (tester) async {
    details = jsonResponse(
      _details(canUpdate: false, isProtected: true, takesLabel: true, label: 'Sweep In'),
    );
    await pumpSection(tester);

    expect(find.text('Protected from sync'), findsOneWidget);
    expect(unlockButton, findsNothing);
    expect(find.text('Sweep In'), findsOneWidget);
    expect(tester.widget<RecurringTapField>(find.byType(RecurringTapField)).onTap, isNull);
  });

  for (final (reason, answer) in [
    ('there is nothing to show', jsonResponse(_details())),
    ('the server is older', http.Response('', 404)),
  ]) {
    testWidgets('takes no room when $reason', (tester) async {
      details = answer;
      await pumpSection(tester);

      expect(tester.getSize(find.byType(TransactionDetailsSection)).height, 0);
    });
  }
}
