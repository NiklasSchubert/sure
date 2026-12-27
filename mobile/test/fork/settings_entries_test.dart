import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_settings_store.dart';
import 'package:sure_mobile/fork/bank_connections_screen.dart';
import 'package:sure_mobile/fork/display_settings_screen.dart';
import 'package:sure_mobile/fork/household_settings_screen.dart';
import 'package:sure_mobile/fork/profile_settings_screen.dart';
import 'package:sure_mobile/fork/security_settings_screen.dart';
import 'package:sure_mobile/fork/server_pages_screen.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/settings_entries.dart';
import 'package:sure_mobile/models/user.dart';

import 'support/account_settings_server.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
  });

  for (final (title, screen) in [
    ('Profile', ProfileSettingsScreen),
    ('Household', HouseholdSettingsScreen),
    ('Display and preferences', DisplaySettingsScreen),
    ('Bank connections', BankConnectionsScreen),
    ('AI, server and web app', ServerPagesScreen),
  ]) {
    testWidgets('leads to $title', (tester) async {
      final server = AccountSettingsServer();
      Session.current.keep<AccountSettingsStore>(() => server.store);
      await server.pump(
        tester,
        Scaffold(
          body: Builder(builder: (context) => ListView(children: forkSettingsRows(context))),
        ),
      );

      await tester.tap(find.text(title));
      await tester.pumpAndSettle();

      expect(find.byType(screen), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  }

  testWidgets('leads to the security page', (tester) async {
    final server = AccountSettingsServer();
    await server.pump(
      tester,
      Scaffold(body: Builder(builder: (context) => ListView(children: forkSettingsRows(context)))),
    );

    await tester.tap(find.text('Sign-in and security'));
    await tester.pumpAndSettle();

    expect(find.byType(SecuritySettingsScreen), findsOneWidget);
  });

  testWidgets('the intro layout has the profile only, like the web', (tester) async {
    final server = AccountSettingsServer();
    server.auth.user =
        User(id: 'ada', email: 'ada@example.com', uiLayout: 'intro', aiEnabled: true);
    await server.pump(
      tester,
      Scaffold(body: Builder(builder: (context) => ListView(children: forkSettingsRows(context)))),
    );

    expect(find.byType(ListTile), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
  });
}
