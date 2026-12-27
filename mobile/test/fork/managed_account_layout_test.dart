import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_logo_screen.dart';
import 'package:sure_mobile/fork/account_manage_screen.dart';
import 'package:sure_mobile/fork/account_pages.dart';
import 'package:sure_mobile/fork/account_sharing_screen.dart';
import 'package:sure_mobile/fork/accounts_manage_screen.dart';
import 'package:sure_mobile/fork/managed_account.dart';
import 'package:sure_mobile/theme/sure_spacing.dart';

import 'support/account_entries_harness.dart';
import 'support/fake_phone_files.dart';
import 'support/managed_account_fixtures.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final loan = accountDetails(
    type: 'loan',
    abilities: {'unlink': true},
    changes: {'name': 'Baufinanzierung Einfamilienhaus', 'subtype': 'mortgage'},
    typeDetails: {
      'rate_type': 'variable',
      'rate_changes': [
        {'effective_date': '2022-01-01', 'rate': '4.25'},
      ],
    },
  );

  final screens = <String, Widget Function(AccountManageServer backend)>{
    'Konto bearbeiten': (backend) => AccountEditScreen(accountId: 'acc', service: backend.service),
    'Konto löschen': (backend) => AccountManageScreen(accountId: 'acc', service: backend.service),
    'Konten verwalten': (backend) => AccountsManageScreen(service: backend.service),
    'Maximiliane Mustermann-Beispiel': (backend) => AccountSharingScreen(accountId: 'acc', service: backend.service),
    'Eigenes Bild hochladen': (backend) => AccountLogoScreen(
          account: ManagedAccount.fromJson(loan),
          service: backend.service,
          files: FakePhoneFiles(),
        ),
    'Konto hinzufügen': (backend) => AccountTypesScreen(service: backend.service),
  };

  for (final MapEntry(key: germanText, value: screenOf) in screens.entries) {
    testWidgets('"$germanText" fits a small phone with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final backend = AccountManageServer(loan)
        ..override = (request) => switch (request.url.path) {
              '/api/v1/accounts' => jsonResponse({
                  'accounts': [loan, accountDetails(id: 'second', type: 'loan')],
                }),
              '/api/v1/account_order' => jsonResponse({'manual': false, 'account_ids': {}}),
              '$accountPath/logo/candidates' => jsonResponse({'candidates': []}),
              '$accountPath/sharing' => jsonResponse({
                  'owner_name': 'Ann',
                  'can_manage': true,
                  'permission': 'owner',
                  'include_in_finances': null,
                  'permissions': ['full_control', 'read_write', 'read_only'],
                  'members': [
                    {
                      'user_id': 'ben',
                      'name': 'Maximiliane Mustermann-Beispiel',
                      'shared': true,
                      'permission': 'read_write',
                    },
                  ],
                }),
              _ => null,
            };

      await backend.pump(
        tester,
        screenOf(backend),
        size: const Size(320, 568),
        texts: const Locale('de'),
      );

      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text(germanText), 200, scrollable: scrollable);
      await tester.fling(scrollable, const Offset(0, -5000), 5000);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  for (final lastRow in ['Konto löschen', 'Eigenes Bild hochladen', 'Konto hinzufügen']) {
    testWidgets('the page with "$lastRow" ends clear of the edge', (tester) async {
      const size = Size(320, 568);
      final backend = AccountManageServer(loan)
        ..override = (request) => request.url.path == '$accountPath/logo/candidates'
            ? jsonResponse({
                'candidates': [
                  for (var i = 0; i < 10; i++)
                    {'choice': 'google-$i', 'label': 'Google $i', 'image': null, 'current': false},
                ],
              })
            : null;
      await backend.pump(tester, screens[lastRow]!(backend), size: size, texts: const Locale('de'));

      await tester.fling(find.byType(Scrollable).first, const Offset(0, -5000), 5000);
      await tester.pumpAndSettle();
      final end = tester.getRect(find.byType(ListTile).last).bottom;
      expect(end, size.height - SureSpacing.huge);
    });
  }
}
