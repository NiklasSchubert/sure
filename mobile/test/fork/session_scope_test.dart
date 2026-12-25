import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bills_cache.dart';
import 'package:sure_mobile/fork/budget_widget_refresh.dart';
import 'package:sure_mobile/fork/phone_files.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/session_scope.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/merchants_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/theme_provider.dart';
import 'package:sure_mobile/providers/transaction_splits_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/settings_screen.dart';

import '../support/fake_sqflite.dart';
import '../support/transaction_edit_fixtures.dart';

class _Home extends StatefulWidget {
  const _Home();

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  final _user = Session.current.userId;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text('Home of $_user'),
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const Text('A pushed screen')),
            ),
            child: const Text('open'),
          ),
        ],
      );
}

void _signIn(String apiKey) =>
    Session.follow(user: null, tokens: null, apiKey: apiKey, isResumed: false);

void main() {
  const channels = [PhoneFiles.channel, MethodChannel('home_widget')];

  setUp(() {
    // A channel without an answer would hang in a widget test
    for (final channel in channels) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
    }
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    FakeSqflite.install();
    Session.reset();
  });

  testWidgets('another user gets screens of their own, without open ones', (tester) async {
    _signIn('anna');
    await tester.pumpWidget(const MaterialApp(home: SessionScope(child: _Home())));
    await tester.pumpAndSettle();
    final anna = Session.current.userId;
    expect(find.text('Home of $anna'), findsOneWidget);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('A pushed screen'), findsOneWidget);

    unawaited(Session.end());
    await tester.pumpAndSettle();
    expect(find.text('A pushed screen'), findsNothing);
    expect(find.text('Home of $anna'), findsNothing);

    _signIn('ben');
    await tester.pumpAndSettle();
    expect(find.text('Home of ${Session.current.userId}'), findsOneWidget);
    expect(Session.current.userId, isNot(anna));
  });

  testWidgets("the next user waits for a load that could bring the old data back",
      (tester) async {
    _signIn('anna');
    final categories = CategoriesProvider();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: categories,
        child: const MaterialApp(home: SessionScope(child: _Home())),
      ),
    );
    await tester.pumpAndSettle();
    final answer = Completer<http.Response>();
    unawaited(http.runWithClient(
      () => categories.fetchCategories(accessToken: 'anna'),
      () => MockClient((_) => answer.future),
    ));

    unawaited(Session.end());
    _signIn('ben');
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Home of'), findsNothing);

    answer.complete(jsonResponse({
      'categories': [
        {'id': 'food', 'name': "Anna's food"},
      ],
    }));
    await tester.pumpAndSettle();
    expect(find.textContaining('Home of'), findsOneWidget);
    expect(categories.categories, isEmpty);
    expect(categories.hasFetched, isFalse);
  });

  testWidgets('a sign-out nobody was there to notice empties the providers later', (tester) async {
    _signIn('anna');
    final categories = CategoriesProvider();
    Future<void> pump(Widget home) => tester.pumpWidget(
          ChangeNotifierProvider.value(value: categories, child: MaterialApp(home: home)),
        );
    await pump(const SessionScope(child: _Home()));
    await tester.pumpAndSettle();
    await http.runWithClient(
      () => categories.fetchCategories(accessToken: 'anna'),
      () => MockClient((_) async => jsonResponse({
            'categories': [
              {'id': 'food', 'name': "Anna's food"},
            ],
          })),
    );

    // As the app does with an expired token
    await pump(const Text('Login'));
    unawaited(Session.end());
    _signIn('ben');
    await tester.pumpAndSettle();
    expect(categories.categories, isNotEmpty);

    await pump(const SessionScope(child: _Home()));
    expect(find.textContaining('Home of'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.textContaining('Home of'), findsOneWidget);
    expect(categories.categories, isEmpty);
    expect(categories.hasFetched, isFalse);
  });

  testWidgets('"Clear local data" in the settings empties the fork caches', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PackageInfo.setMockInitialValues(
      appName: 'Sure',
      packageName: 'am.sure.mobile',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
    tester.view.physicalSize = const Size(1000, 7000);
    addTearDown(tester.view.reset);
    await BillsCache().save([{'id': 'rent'}]);
    expect(await BillsCache().load(), isNotNull);
    FakeSqflite.instance.transactions = [
      {...cachedTransaction().toDatabaseMap(), 'sync_status': 'pending'},
    ];
    final widgetData = <String, Object?>{budgetWidgetSnapshotKey: 'budget'};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (call) async {
        final arguments = call.arguments;
        if (call.method == 'saveWidgetData' && arguments is Map) {
          widgetData['${arguments['id']}'] = arguments['data'];
        }
        return true;
      },
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => AccountsProvider()),
          ChangeNotifierProvider(create: (_) => CategoriesProvider()),
          ChangeNotifierProvider(create: (_) => MerchantsProvider()),
          ChangeNotifierProvider(create: (_) => TagsProvider()),
          ChangeNotifierProvider(create: (_) => TransactionsProvider()),
          ChangeNotifierProvider(create: (_) => TransactionSplitsProvider()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SettingsScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(SettingsScreen)));
    await tester.tap(find.text(l10n.settingsClearDataTitle));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 new or deleted transaction is not'), findsOneWidget);
    await tester.tap(find.text(l10n.settingsClearData));
    await tester.pumpAndSettle();

    expect(find.text(l10n.settingsClearDataSuccessDetailed), findsOneWidget);
    expect(await BillsCache().load(), isNull);
    expect(widgetData, {budgetWidgetSnapshotKey: null});

    FakeSqflite.instance.transactions = [
      {...cachedTransaction().toDatabaseMap(), 'sync_status': 'pending'},
    ];
    await tester.tap(find.text(l10n.settingsSignOut));
    await tester.pumpAndSettle();
    expect(find.textContaining('deleted if someone else signs in'), findsOneWidget);
  });
}
