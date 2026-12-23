import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/services/account_detail_service.dart';
import 'package:sure_mobile/widgets/account_detail_header.dart';

import '../support/signed_in_auth.dart';

const _unavailable = 'Kontodetails sind vorübergehend nicht verfügbar';
const _refused = {'success': false, 'error': 'Failed to fetch'};

final _account = Account(
  id: 'depot',
  name: 'Depot',
  balance: '100',
  currency: 'EUR',
  classification: 'asset',
  accountType: 'investment',
);

class _Service extends AccountDetailService {
  Map<String, dynamic> balances = {'success': true, 'balances': <Object>[]};
  Map<String, dynamic> holdings = {'success': true, 'holdings': <Object>[]};
  Completer<void>? pending;

  @override
  Future<Map<String, dynamic>> getAccountDetail({
    required String accessToken,
    required String accountId,
  }) async {
    await pending?.future;
    return {'success': true, 'account': _account};
  }

  @override
  Future<Map<String, dynamic>> getBalances({
    required String accessToken,
    required String accountId,
    int perPage = 30,
  }) async =>
      balances;

  @override
  Future<Map<String, dynamic>> getHoldings({
    required String accessToken,
    required String accountId,
    int perPage = 5,
  }) async =>
      holdings;
}

void main() {
  late _Service service;

  setUp(() => service = _Service());

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: PendingAuthProvider()),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
        ],
        child: MaterialApp(
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: AccountDetailHeader(account: _account, accountDetailService: service),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (missing, fail) in <(String, void Function(_Service))>[
    ('balances', (service) => service.balances = _refused),
    ('holdings', (service) => service.holdings = _refused),
  ]) {
    testWidgets('a refresh that gets no $missing says so', (tester) async {
      await pump(tester);
      expect(find.text(_unavailable), findsNothing);

      fail(service);
      final pending = service.pending = Completer<void>();
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsNothing);

      pending.complete();
      await tester.pumpAndSettle();
      expect(find.text(_unavailable), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
    });
  }
}
