import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/transactions_tab_screen.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';

import '../support/category_fakes.dart';
import '../support/tag_fakes.dart';
import 'support/account_entries_harness.dart';
import 'support/managed_account_fixtures.dart';

/// The page of an account, opened from another one.
class _Home extends StatelessWidget {
  const _Home();

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => MultiProvider(
              providers: [
                ChangeNotifierProvider<CategoriesProvider>(create: (_) => FakeCategoriesProvider([])),
                ChangeNotifierProvider<TagsProvider>(create: (_) => FakeTagsProvider([])),
              ],
              child: TransactionsTabScreen(account: testAccount()),
            ),
          ),
        ),
        child: const Text('Open'),
      );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle(WidgetTester tester) async {
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await settle(tester);
  }

  testWidgets('leads to managing the account, and the page goes with it', (tester) async {
    final backend = AccountManageServer();
    await http.runWithClient(() async {
      await backend.pump(tester, const _Home());
      await tap(tester, find.text('Open'));

      await tap(tester, find.byTooltip('More actions'));
      await tap(tester, find.text('Manage account'));
      expect(find.text('Edit account'), findsOneWidget);

      await tester.ensureVisible(find.text('Delete account'));
      await tap(tester, find.text('Delete account'));
      await tap(tester, find.widgetWithText(FilledButton, 'Delete account'));
      expect(find.text('Open'), findsOneWidget);
      expect(find.byType(TransactionsTabScreen), findsNothing);
    }, () => backend.server.client);
  });

  testWidgets('shows a new name at once', (tester) async {
    final backend = AccountManageServer();
    await http.runWithClient(() async {
      await backend.pump(tester, const _Home());
      await tap(tester, find.text('Open'));
      expect(find.text('Depot'), findsWidgets);

      backend.server.accounts.recalculated = [
        Account(
          id: 'acc',
          name: 'Giro',
          balance: '€1.00',
          currency: 'EUR',
          classification: 'asset',
          accountType: 'depository',
        ),
      ];
      await backend.server.accounts.fetchAccounts(accessToken: 'token');
      await settle(tester);
      expect(find.text('Giro'), findsWidgets);
      expect(find.text('Depot'), findsNothing);
    }, () => backend.server.client);
  });
}
