import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/transaction_merchant_match_section.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/merchants_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transaction_splits_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/transaction_edit_screen.dart';
import 'package:sure_mobile/services/transaction_splits_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_button.dart';

import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/merchant_fakes.dart';
import '../support/tag_fakes.dart';
import '../support/transaction_edit_fixtures.dart';
import '../support/transaction_page.dart';
import 'support/account_entries_harness.dart' show CountingAuth;

const _path = '/api/v1/transactions/tx/merchant_match';

Map<String, Object?> _match({
  String kind = 'contains',
  String? original = 'NETFLIX.COM 8812',
  String? via,
  String? origin,
  bool canUndo = true,
}) =>
    {
      'can_undo': canUndo,
      'merchant_match': {
        'match_kind': kind,
        'name': 'netflix',
        'matched_on': original == null ? 'transaction_name' : 'merchant_name',
        'original_merchant_name': original,
        'via_merchant_name': via,
        'origin': origin,
      },
    };

final _suggestion = {
  'can_undo': true,
  'merchant_match': null,
  'merchant_suggestion': {
    'brand': 'Netflix',
    'transactions_count': 2,
    'merchant': {'id': 'netflix', 'name': 'NETFLIX.COM 8812', 'type': 'ProviderMerchant'},
    'target': {'id': 'own', 'name': 'Netflix', 'type': 'FamilyMerchant'},
  },
};

OfflineTransaction _transaction({String? merchantId = 'netflix'}) => OfflineTransaction(
      id: 'tx',
      localId: 'local',
      accountId: 'checking',
      name: 'Card payment',
      date: '2026-11-15',
      amount: '€12.50',
      amountDecimal: '12.5',
      currency: 'EUR',
      nature: 'expense',
      merchantId: merchantId,
      merchantName: merchantId == null ? null : 'Netflix',
      splitParent: false,
      splitChild: false,
      syncStatus: SyncStatus.synced,
    );

void main() {
  late List<http.Request> matchRequests;
  late List<http.Request> answers;
  late List<String> calls;
  late http.Response Function() onRead;
  late FutureOr<http.Response> Function() onUndo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    recordMeta({...manualOrigin, 'kind': 'standard'});
    matchRequests = [];
    answers = [];
    calls = [];
    onRead = () => jsonResponse(_match());
    onUndo = () => jsonResponse(transactionJson());
  });

  Future<void> onPage(
    WidgetTester tester,
    Future<void> Function() body, {
    OfflineTransaction? transaction,
  }) {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = MockClient((request) async {
      if (request.url.path.startsWith('/api/v1/merchant_suggestions/')) {
        answers.add(request);
        return request.url.path.endsWith('/reject')
            ? http.Response('', 204)
            : jsonResponse({'id': 'own', 'name': 'Netflix', 'type': 'FamilyMerchant'});
      }
      if (request.url.path != _path) return jsonResponse(transactionJson());
      matchRequests.add(request);
      return request.method == 'DELETE' ? onUndo() : onRead();
    });

    return http.runWithClient(() async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>(create: (_) => CountingAuth()),
            ChangeNotifierProvider<CategoriesProvider>(create: (_) => FakeCategoriesProvider([])),
            ChangeNotifierProvider<MerchantsProvider>(create: (_) => FakeMerchantsProvider([])),
            ChangeNotifierProvider<TagsProvider>(create: (_) => FakeTagsProvider([])),
            ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: false)),
            ChangeNotifierProvider<TransactionsProvider>(
              create: (_) => FakeTransactionsProvider(calls),
            ),
            ChangeNotifierProvider(
              create: (_) =>
                  TransactionSplitsProvider(service: TransactionSplitsService(client: client)),
            ),
          ],
          child: MaterialApp(
            theme: SureTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          TransactionEditScreen(transaction: transaction ?? _transaction()),
                    ),
                  ),
                  child: const Text('List'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('List'));
      await tester.pumpAndSettle();
      await body();
    }, () => client);
  }

  Future<void> undo(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(SureButton, 'Undo'));
    await tester.pumpAndSettle();
  }

  final page = find.byType(TransactionEditScreen);

  for (final (kind, original, reason) in [
    ('exact', 'NETFLIX.COM', 'Replaces "NETFLIX.COM".'),
    ('starts_with', 'NETFLIX.COM', 'Replaces "NETFLIX.COM", which starts with "netflix".'),
    ('contains', 'NETFLIX.COM', 'Replaces "NETFLIX.COM", which contains "netflix".'),
    ('exact', null, 'The transaction is named "netflix".'),
    ('starts_with', null, 'The name of the transaction starts with "netflix".'),
    ('contains', null, 'The name of the transaction contains "netflix".'),
  ]) {
    testWidgets('gives the reason: $reason', (tester) async {
      onRead = () => jsonResponse(_match(kind: kind, original: original));
      await onPage(tester, () async {
        expect(find.text('Matched automatically'), findsOneWidget);
        expect(find.text(reason), findsOneWidget);
      });
    });
  }

  testWidgets('says which merge led to the rule', (tester) async {
    onRead = () => jsonResponse(_match(original: 'NFLX', via: 'Netflix'));
    await onPage(tester, () async {
      expect(find.text('Replaces "NFLX", which was merged into "Netflix".'), findsOneWidget);
    });
  });

  testWidgets('says that a known spelling was recognized', (tester) async {
    onRead = () => jsonResponse(_match(kind: 'exact', origin: 'brand'));
    await onPage(tester, () async {
      expect(
        find.text('Replaces "NETFLIX.COM 8812", a known spelling of this brand.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('asks about the merchant, and closes the outdated page once merged', (tester) async {
    onRead = () => jsonResponse(_suggestion);
    await onPage(tester, () async {
      expect(find.text('Matched automatically'), findsNothing);
      expect(find.text('Probably Netflix. Merge?'), findsOneWidget);

      await tester.tap(find.widgetWithText(SureButton, 'Merge'));
      await tester.pumpAndSettle();
      expect(answers.single.url.path, '/api/v1/merchant_suggestions/merge');
      expect(page, findsNothing);
      expect(find.text('Merchants merged'), findsOneWidget);
    });
  });

  testWidgets('a declined question leaves the page as it is', (tester) async {
    onRead = () => jsonResponse(_suggestion);
    await onPage(tester, () async {
      await tester.tap(find.widgetWithText(SureButton, 'Not the same'));
      await tester.pumpAndSettle();

      expect(answers.single.url.path, '/api/v1/merchant_suggestions/reject');
      expect(find.text('Probably Netflix. Merge?'), findsNothing);
      expect(page, findsOneWidget);
    });
  });

  testWidgets('does not merge over unsaved edits', (tester) async {
    onRead = () => jsonResponse(_suggestion);
    await onPage(tester, () async {
      await tester.enterText(nameField, 'Typed');
      await tester.tap(find.widgetWithText(SureButton, 'Merge'));
      await tester.pumpAndSettle();

      expect(answers, isEmpty);
      expect(find.textContaining('You have unsaved changes'), findsOneWidget);
    });
  });

  testWidgets('undoes the match and closes the outdated page', (tester) async {
    await onPage(tester, () async {
      await undo(tester);

      expect(matchRequests.last.method, 'DELETE');
      expect(page, findsNothing);
      expect(find.text('The transaction has its previous merchant again'), findsOneWidget);
      expect(calls, ['reload transactions', 'sync transactions']);
    });
  });

  testWidgets('does not undo over unsaved edits', (tester) async {
    await onPage(tester, () async {
      await tester.enterText(nameField, 'Typed');
      await undo(tester);

      expect(matchRequests.map((request) => request.method), ['GET']);
      expect(find.textContaining('You have unsaved changes'), findsOneWidget);
      expect(page, findsOneWidget);
    });
  });

  testWidgets('says why undoing failed and stays', (tester) async {
    onUndo = () => jsonResponse({'error': 'no_match', 'message': 'Nothing to undo'}, 422);
    await onPage(tester, () async {
      onRead = () => jsonResponse({'can_undo': true, 'merchant_match': null});
      await undo(tester);

      expect(find.text('Nothing to undo'), findsOneWidget);
      expect(find.text('Matched automatically'), findsNothing);
      expect(page, findsOneWidget);
    });
  });

  testWidgets('offers no undo without the right to it', (tester) async {
    onRead = () => jsonResponse(_match(canUndo: false));
    await onPage(tester, () async {
      expect(find.text('Matched automatically'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
    });
  });

  testWidgets('shows nothing for other merchants and on an older server', (tester) async {
    for (final answer in [
      jsonResponse({'can_undo': true, 'merchant_match': null}),
      jsonResponse({'status': 404, 'error': 'Not Found'}, 404),
    ]) {
      onRead = () => answer;
      await onPage(tester, () async {
        expect(find.byType(TransactionMerchantMatchSection), findsOneWidget);
        expect(find.text('Matched automatically'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
      });
      await tester.pumpWidget(const SizedBox());
    }
    expect(matchRequests, hasLength(2));
  });

  testWidgets('does not ask about a transaction without a merchant', (tester) async {
    await onPage(tester, transaction: _transaction(merchantId: null), () async {
      expect(matchRequests, isEmpty);
    });
  });
}
