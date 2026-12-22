import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/budgets_tab.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/services/budgets_service.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/budget_fixtures.dart';

void main() {
  testWidgets('a category change reloads the month being shown', (tester) async {
    final requests = <http.Request>[];
    final bankSync = BankSyncController(
      service: BankSyncService(),
      accessToken: () async => null,
      refreshData: () async {},
      isOnline: () => false,
    );
    final surePull = SurePullClock(SyncService());
    addTearDown(bankSync.dispose);
    addTearDown(surePull.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
          ChangeNotifierProvider.value(value: bankSync),
          ChangeNotifierProvider.value(value: surePull),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BudgetsTab(
            service: BudgetsService(
              client: budgetsMockClient(
                budgets: [
                  budgetJson(),
                  budgetJson(
                    id: 'budget_aug',
                    name: 'August 2026',
                    startDate: '2026-08-01',
                    endDate: '2026-08-31',
                    current: false,
                  ),
                ],
                log: requests,
              ),
            ),
            clock: () => DateTime(2026, 10, 19),
            accessTokenLoader: () async => 'token',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('October 2026'), findsOneWidget);

    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
    }
    expect(find.text('August 2026'), findsOneWidget);

    requests.clear();
    categoryRevision.value++;
    await tester.pumpAndSettle();

    expect(find.text('August 2026'), findsOneWidget);
    expect(requests.map((r) => r.url.path), contains('/api/v1/budgets/budget_aug'));
    expect(tester.takeException(), isNull);
  });
}
