import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/strings/bulk_edit_strings.dart';
import 'package:sure_mobile/fork/strings/recurring_strings.dart';
import 'package:sure_mobile/fork/strings/sync_status_strings.dart';
import 'package:sure_mobile/fork/strings/transaction_strings.dart';
import 'package:sure_mobile/fork/strings/transfer_strings.dart';

void main() {
  const english = Locale('en');
  const swedish = Locale('sv');
  const german = Locale('de');

  Future<void> pumpOnPhone(
    WidgetTester tester, {
    required Locale phone,
    required List<Locale> appLocales,
  }) async {
    tester.platformDispatcher.localesTestValue = [phone];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: appLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(builder: (context) => Text(RecurringStrings.of(context).overdue)),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('on a phone', () {
    testWidgets('German stays English while the app has no German', (tester) async {
      await pumpOnPhone(
        tester,
        phone: const Locale('de', 'DE'),
        appLocales: [english, swedish],
      );

      expect(find.text('Overdue'), findsOneWidget);
    });

    testWidgets('German turns German once the app supports it', (tester) async {
      await pumpOnPhone(
        tester,
        phone: const Locale('de', 'DE'),
        appLocales: [english, swedish, german],
      );

      expect(find.text('Überfällig'), findsOneWidget);
    });

    testWidgets('Swedish gets English', (tester) async {
      await pumpOnPhone(
        tester,
        phone: const Locale('sv', 'SE'),
        appLocales: [english, swedish, german],
      );

      expect(find.text('Overdue'), findsOneWidget);
    });
  });

  test('shared words follow the language too', () {
    expect(const TransferStrings(english).transfer, 'Transfer');
    expect(const TransferStrings(german).transfer, 'Überweisung');
  });

  test('counts have a singular and a plural in both languages', () {
    String count(Locale locale, int count) => TransactionStrings(locale).transactionCount(count);

    expect([count(english, 1), count(english, 2)], ['1 transaction', '2 transactions']);
    expect([count(german, 1), count(german, 2)], ['1 Transaktion', '2 Transaktionen']);
  });

  test('German words the age of the last sync', () {
    const strings = SyncStatusStrings(german);

    expect(strings.bankSyncedAgo(const Duration(seconds: 40)), 'Bank gerade eben');
    expect(strings.bankSyncedAgo(const Duration(minutes: 12)), 'Bank vor 12 Min.');
    expect(strings.bankSyncedAgo(const Duration(hours: 2)), 'Bank vor 2 Std.');
    expect(strings.sureSyncedAgo(const Duration(days: 1)), 'Sure vor 1 Tag');
    expect(strings.sureSyncedAgo(const Duration(days: 2)), 'Sure vor 2 Tagen');
  });

  test('German puts the names inside the overwrite warning', () {
    const strings = BulkEditStrings(german);

    expect(
      strings.tagOverwriteWarning(['Miete']),
      'Diese Aktion würde Tags in der Transaktion Miete überschreiben',
    );
    expect(
      strings.tagOverwriteWarning(['Miete', 'Gym', 'Bäcker']),
      'Diese Aktion würde Tags in den Transaktionen Miete, Gym und 1 weiteren überschreiben',
    );
  });
}
