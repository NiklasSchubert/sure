import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/merchants_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transaction_splits_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/transaction_split_screen.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../../support/category_fakes.dart';
import '../../support/merchant_fakes.dart';
import '../../support/tag_fakes.dart';
import 'transfer_fixtures.dart';

const phoneSize = Size(360, 800);
const navigationBarHeight = 48.0;

/// A phone whose app draws behind the system's navigation bar.
void usePhone(WidgetTester tester, {double keyboardHeight = 0}) {
  final isKeyboardOpen = keyboardHeight > 0;
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = phoneSize
    ..viewPadding = const FakeViewPadding(bottom: navigationBarHeight)
    ..padding = FakeViewPadding(bottom: isKeyboardOpen ? 0 : navigationBarHeight)
    ..viewInsets = FakeViewPadding(bottom: keyboardHeight);
  addTearDown(tester.view.reset);
}

Widget phoneApp(Widget screen) => MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: FakeAuthProvider()),
        ChangeNotifierProvider<ConnectivityService>.value(value: FakeConnectivity()),
        ChangeNotifierProvider<CategoriesProvider>.value(
          value: FakeCategoriesProvider([])
            ..categories = [models.Category(id: 'food', name: 'Food')],
        ),
        ChangeNotifierProvider<AccountsProvider>.value(
          value: FakeAccountsProvider([account('checking'), account('savings')]),
        ),
        ChangeNotifierProvider<TagsProvider>.value(value: FakeTagsProvider([])),
        ChangeNotifierProvider<MerchantsProvider>.value(value: FakeMerchantsProvider([])),
        ChangeNotifierProvider<TransactionsProvider>.value(value: FakeTransactionsProvider([])),
        ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
        ChangeNotifierProvider(create: (_) => TransactionSplitsProvider()),
      ],
      child: MaterialApp(
        theme: SureTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: screen,
      ),
    );

Widget splitScreen() => TransactionSplitScreen(
      target: SplitEditorTarget(
        transactionId: 'parent',
        accountId: 'checking',
        name: 'Supermarket',
        date: '2026-06-01',
        currency: 'EUR',
        categoryId: 'food',
        amountUnits: BigInt.from(100),
      ),
    );
