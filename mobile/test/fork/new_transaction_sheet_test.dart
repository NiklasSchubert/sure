import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/new_transaction_sheet.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/models/transaction_tag.dart';
import 'package:sure_mobile/providers/tags_provider.dart';

import '../support/category_fakes.dart';
import '../support/tag_fakes.dart';
import 'support/transfer_fixtures.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a new transaction can become a transfer from the same account', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final bankSync = BankSyncController(
      service: BankSyncService(),
      accessToken: () async => null,
      refreshData: () async {},
      isOnline: () => false,
    );
    final surePull = SurePullClock(SyncService());
    addTearDown(bankSync.dispose);
    addTearDown(surePull.dispose);
    bool? isCreated;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: FakeAuthProvider()),
          ChangeNotifierProvider<ConnectivityService>.value(value: FakeConnectivity()),
          ChangeNotifierProvider<CategoriesProvider>.value(value: FakeCategoriesProvider([])),
          ChangeNotifierProvider<AccountsProvider>.value(
            value: FakeAccountsProvider([account('checking'), account('savings')]),
          ),
          ChangeNotifierProvider<TagsProvider>.value(
            value: FakeTagsProvider([])
              ..hasFetched = true
              ..tags = [TransactionTag(id: 'trip', name: 'Trip')],
          ),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // Below the navigator, where the scope sits in the app
          home: MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: bankSync),
              ChangeNotifierProvider.value(value: surePull),
            ],
            child: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async =>
                      isCreated = await showNewTransactionSheet(context, account('savings')),
                  child: const Text('add'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();
    expect(find.text('Account savings'), findsOneWidget);

    await tester.tap(find.text('Transfer between accounts'));
    await tester.pumpAndSettle();
    expect(find.text('New transfer'), findsOneWidget);
    final from = tester.widget<DropdownButton<String?>>(
      find.byWidgetPredicate((widget) => widget is DropdownButton<String?>).first,
    );
    expect(from.value, 'savings');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(isCreated, isFalse);
  });
}
