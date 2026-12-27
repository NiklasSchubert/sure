import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_settings_store.dart';
import 'package:sure_mobile/fork/phone_files.dart';
import 'package:sure_mobile/fork/sample_data_reset_tile.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/strings/household_members_strings.dart';

import '../support/fake_sqflite.dart';
import '../support/messages.dart';
import 'support/account_settings_server.dart';

class _Auth extends SettingsAuth {
  int signOuts = 0;

  @override
  Future<void> logout() async => signOuts++;
}

void main() {
  const strings = HouseholdMembersStrings(Locale('en'));
  late AccountSettingsServer server;
  late _Auth auth;
  late http.Response answer;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    FakeSqflite.install();
    Session.reset();
    auth = _Auth();
    server = AccountSettingsServer(auth: auth);
    answer = jsonResponse({'message': 'ok', 'status': 'queued'}, 202);
    server.intercept =
        (request) => request.url.path == '/api/v1/users/reset/sample_data' ? answer : null;
    Session.current.keep<AccountSettingsStore>(() => server.store);
  });

  Future<void> pump(WidgetTester tester) =>
      server.pump(tester, const Scaffold(body: SampleDataResetTile(isEnabled: true)));

  Future<void> confirm(WidgetTester tester) => http.runWithClient(() async {
        await tester.tap(find.text(strings.sampleData));
        await tester.pumpAndSettle();
        await tester.tap(find.text(strings.sampleDataAction));
        await tester.pumpAndSettle();
      }, () => server.client);

  testWidgets('resets after a question and signs out', (tester) async {
    await pump(tester);
    await tester.tap(find.text(strings.sampleData));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);

    await confirm(tester);
    expect(server.writes, [['POST', 'users/reset/sample_data', null]]);
    expect(auth.signOuts, 1);
    expectPlainMessage(tester, strings.sampleDataStarted);
  });

  for (final (reason, response, message) in [
    ('an older server', jsonResponse({'status': 404, 'error': 'Not Found'}, 404), 'Your server'),
    ('a refusal', jsonResponse({'error': 'forbidden', 'message': 'no'}, 403), 'You may not'),
  ]) {
    testWidgets('stays signed in after $reason', (tester) async {
      answer = response;
      await pump(tester);
      await confirm(tester);

      expect(find.textContaining(message), findsOneWidget);
      expect(auth.signOuts, 0);
    });
  }

  for (final (outcome, status) in [('success', 202), ('a failure', 503)]) {
    testWidgets('leaves whoever signed in meanwhile alone after $outcome', (tester) async {
      for (final channel in [PhoneFiles.channel, const MethodChannel('home_widget')]) {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (_) async => null);
      }
      final reply = Completer<http.Response>();
      server.intercept = (_) => reply.future;
      await pump(tester);
      await http.runWithClient(() async {
        await tester.tap(find.text(strings.sampleData));
        await tester.pumpAndSettle();
        await tester.tap(find.text(strings.sampleDataAction));
        await tester.pump(const Duration(seconds: 1));
      }, () => server.client);
      expect(server.writes, hasLength(1));

      await Session.end();
      Session.follow(user: null, tokens: null, apiKey: 'ben', isResumed: false);
      final bensRow = {'local_id': 'bens', 'sync_status': 'pending'};
      FakeSqflite.instance.transactions = [bensRow];
      reply.complete(jsonResponse(const <String, Object>{}, status));
      await tester.pumpAndSettle();

      expect(auth.signOuts, 0);
      expect(FakeSqflite.instance.transactions, [bensRow]);
      expect(find.byType(SnackBar), findsNothing);
    });
  }

  testWidgets('may have started when the answer is missing', (tester) async {
    answer = jsonResponse(null, 504);
    await pump(tester);
    await confirm(tester);

    expectErrorMessage(tester, strings.sampleDataUnanswered);
    expect(auth.signOuts, 0);
  });

  testWidgets('is hidden from members', (tester) async {
    await pump(tester);
    expect(find.byType(ListTile), findsOneWidget);

    server.becomeMember();
    await server.store.load('token');
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
  });
}
