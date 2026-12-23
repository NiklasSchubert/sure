import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/budgets_tab.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/insight_link.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/insight_fixtures.dart';

void main() {
  for (final (screen, reloads) in [
    (BudgetsTab(accessTokenLoader: () async => null), 1),
    (Scaffold(appBar: AppBar()), 0),
  ]) {
    testWidgets('closing ${screen.runtimeType} reloads the Budgets tab $reloads times',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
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
            ChangeNotifierProvider<AuthProvider>(create: (_) => SignedInAuthProvider()),
            ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
            ChangeNotifierProvider.value(value: bankSync),
            ChangeNotifierProvider.value(value: surePull),
          ],
          child: MaterialApp(
            theme: SureTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => openInsightLink(context, (label: 'Open', screen: screen)),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      final revision = categoryRevision.value;

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(screen.runtimeType), findsWidgets);
      expect(categoryRevision.value, revision);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(categoryRevision.value, revision + reloads);
      expect(tester.takeException(), isNull);
    });
  }
}
