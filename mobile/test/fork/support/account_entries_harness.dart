import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/account_recalculation.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/device_locale.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../../support/category_fakes.dart';

Account testAccount({String type = 'depository', String balance = '1.000,00 €'}) => Account(
      id: 'acc',
      name: 'Depot',
      balance: balance,
      currency: 'EUR',
      classification: 'asset',
      accountType: type,
    );

class FakeAccounts extends ChangeNotifier implements AccountsProvider {
  @override
  List<Account> accounts;

  /// What the server has once an account is recalculated.
  List<Account>? recalculated;

  /// Keeps the cached accounts and says nothing, as the real one does.
  bool failsToLoad = false;

  int loads = 0;

  FakeAccounts(this.accounts);

  @override
  bool get isLoading => false;

  @override
  Future<bool> fetchAccounts({required String accessToken, bool forceSync = false}) async {
    loads++;
    if (!failsToLoad) accounts = recalculated ?? accounts;
    notifyListeners();
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class CountingAuth extends ChangeNotifier implements AuthProvider {
  int tokenRequests = 0;

  /// What a slow renewal of the token waits for.
  Future<void>? renewal;

  @override
  Future<String?> getValidAccessToken() async {
    tokenRequests++;
    await renewal;
    return 'token';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

http.Response jsonResponse(Object? body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

typedef Respond = FutureOr<http.Response> Function(http.Request request);

/// A server with one account. A recalculation starts with every write: it waits
/// at first, then is [recalculationStatus].
class AccountServer {
  final requests = <http.Request>[];
  final auth = CountingAuth();
  final accounts = FakeAccounts([testAccount()]);
  final transactionCalls = <String>[];
  Respond respond;
  String recalculationStatus = 'completed';
  int _writes = 0;
  int _seenWaiting = 0;

  AccountServer(this.respond);

  late final client = MockClient((request) async {
    if (request.url.path.endsWith('/recalculation')) {
      final isWaiting = _seenWaiting < _writes;
      final status = switch (_writes) {
        0 => 'completed',
        _ when isWaiting => 'pending',
        _ => recalculationStatus,
      };
      _seenWaiting = _writes;
      return jsonResponse({
        'id': 'job-$_writes',
        'status': status,
        'in_progress': status == 'pending' || status == 'syncing',
      });
    }
    if (request.method == 'GET' && request.url.path == '/api/v1/accounts/acc') {
      final account = (accounts.recalculated ?? accounts.accounts).single;
      return jsonResponse({'balance': account.balance});
    }
    requests.add(request);
    final isWrite = request.method != 'GET' && !request.url.path.endsWith('/preview');
    if (isWrite) _writes++;
    return respond(request);
  });

  late final recalculations = AccountRecalculations(
    accounts: accounts,
    signedInUser: () => 'user',
    service: RecalculationService(client: client),
    pause: (_) => recalculationStatus == 'syncing' ? Completer<void>().future : Future.value(),
  );

  List<http.Request> sent(String method) =>
      requests.where((request) => request.method == method).toList();

  Map<String, dynamic> bodyOf(http.Request request) =>
      jsonDecode(request.body) as Map<String, dynamic>;

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    bool hideAmounts = false,
    bool settles = true,
    Size size = const Size(540, 1600),
    Locale texts = const Locale('en'),
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    const germany = Locale('de', 'DE');
    tester.platformDispatcher.localeTestValue = germany;
    tester.platformDispatcher.localesTestValue = const [germany];
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await loadDeviceDateFormats();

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
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<AccountsProvider>.value(value: accounts),
          ChangeNotifierProvider<TransactionsProvider>.value(
            value: FakeTransactionsProvider(transactionCalls),
          ),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hideAmounts)),
          ChangeNotifierProvider.value(value: bankSync),
          ChangeNotifierProvider.value(value: surePull),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // The formats are the German ones of the phone, whatever the texts
          locale: texts,
          home: screen,
        ),
      ),
    );
    if (settles) await tester.pumpAndSettle();
  }
}
