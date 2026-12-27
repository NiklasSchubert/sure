import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import 'category_fakes.dart';

/// Shows [page] on a phone with what the pages for rules read.
Future<void> pumpRulePage(
  WidgetTester tester,
  Widget page, {
  Locale locale = const Locale('en'),
  double textScale = 1,
  bool settles = true,
  bool hideAmounts = false,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hideAmounts)),
        ChangeNotifierProvider<CategoriesProvider>(create: (_) => FakeCategoriesProvider([])),
        ChangeNotifierProvider(
          create: (_) => BankSyncController(
            service: BankSyncService(),
            accessToken: () async => null,
            refreshData: () async {},
            isOnline: () => false,
          ),
        ),
        ChangeNotifierProvider(create: (_) => SurePullClock(SyncService())),
      ],
      child: MaterialApp(
        theme: SureTheme.light,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  if (settles) await tester.pumpAndSettle();
}
