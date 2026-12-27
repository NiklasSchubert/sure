import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/strings/transaction_edit_strings.dart';
import 'package:sure_mobile/fork/transaction_color_block.dart';
import 'package:sure_mobile/fork/transaction_figures_section.dart';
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
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_button.dart';
import 'package:sure_mobile/widgets/transaction_split_section.dart';

import '../support/calculator.dart';
import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/feedback.dart';
import '../support/merchant_fakes.dart';
import '../support/messages.dart';
import '../support/tag_fakes.dart';
import '../support/taps.dart';
import '../support/transaction_edit_fixtures.dart';
import '../support/transaction_page.dart';
import '../support/unsaved_edits.dart';

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  Future<String?> getValidAccessToken() async => 'token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DeletingTransactionsProvider extends FakeTransactionsProvider {
  // Created in the test, as only its own zone completes it in fake time
  late final answer = Completer<bool>();

  _DeletingTransactionsProvider() : super([]);

  @override
  Future<bool> deleteTransaction({required String accessToken, required String transactionId}) =>
      answer.future;
}

const _strings = TransactionEditStrings(Locale('en'));

void main() {
  late List<http.Request> requests;
  late FutureOr<http.Response> Function(http.Request request) respond;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    recordMeta(manualOrigin);
    requests = [];
    respond = (_) => jsonResponse(transactionJson());
  });

  Future<void> onPage(
    WidgetTester tester,
    Future<void> Function() body, {
    OfflineTransaction? transaction,
    TransactionsProvider? transactions,
    bool hideAmounts = false,
    Size size = const Size(1080, 3200),
  }) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = MockClient((request) async {
      // Asked for whenever the page opens, and tested with its section
      if (request.url.path.endsWith('/transactions/tx/details')) return http.Response('', 404);
      requests.add(request);
      return respond(request);
    });

    return http.runWithClient(() async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>(create: (_) => _FakeAuthProvider()),
            ChangeNotifierProvider<CategoriesProvider>(create: (_) => FakeCategoriesProvider([])),
            ChangeNotifierProvider<MerchantsProvider>(create: (_) => FakeMerchantsProvider([])),
            ChangeNotifierProvider<TagsProvider>(create: (_) => FakeTagsProvider([])),
            ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hideAmounts)),
            ChangeNotifierProvider<TransactionsProvider>(
              create: (_) => transactions ?? FakeTransactionsProvider([]),
            ),
            ChangeNotifierProvider(create: (_) => TransactionSplitsProvider()),
          ],
          child: MaterialApp(
            theme: SureTheme.light,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          TransactionEditScreen(transaction: transaction ?? cachedTransaction()),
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

  Finder inSection(Finder matching) =>
      find.descendant(of: find.byType(TransactionFiguresSection), matching: matching);
  final saveButton = find.byType(FloatingActionButton);
  final page = find.byType(TransactionEditScreen);
  Future<void> expectLockReason(WidgetTester tester, String reason) async {
    expect(inSection(find.text(reason)), findsNothing);
    await tester.tap(find.byTooltip(_strings.whyLocked));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AlertDialog, reason), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  Iterable<http.Request> patches() => requests.where((request) => request.method == 'PATCH');

  testWidgets('changes date, type and amount, then closes', (tester) async {
    await onPage(tester, () async {
      await tester.tap(find.text('Nov 15, 2026'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('3'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Income'));
      await enterAmount(tester, '20.5');
      await tester.pump();
      expect(find.text('Nov 3, 2026'), findsOneWidget);

      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      final body = jsonDecode(patches().single.body) as Map;
      expect(body['transaction'], {
        'date': '2026-11-03',
        'amount': '20.5',
        'nature': 'income',
        'user_modified': true,
      });
      expect(FakeSqflite.instance.transactions.single['server_id'], 'tx');
      expect(page, findsNothing);
      expect(find.text('List'), findsOneWidget);
    });
  });

  testWidgets('an empty name is not sent, even when scrolled away', (tester) async {
    await onPage(tester, size: const Size(1080, 500), () async {
      await tester.enterText(nameField, '');
      await tester.pump();
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -5000));
      await tester.pumpAndSettle();
      expect(nameField.hitTestable(), findsNothing);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(patches(), isEmpty);
      expect(page, findsOneWidget);
      expectErrorMessage(tester, _strings.checkFields);
      expect(nameField.hitTestable(), findsOneWidget);
    });
  });

  for (final (stored, shown) in [
    ('12.3456', '€12.3456'),
    ('999999999999999.9999', '€999,999,999,999,999.9999'),
  ]) {
    testWidgets('a stored $stored shows, and confirming it untouched changes nothing',
        (tester) async {
      final transaction = cachedTransaction(amountDecimal: stored);
      await onPage(tester, transaction: transaction, () async {
        expect(inSection(find.text(shown)), findsOneWidget);
        await tester.tap(amountButton);
        await tester.pumpAndSettle();
        expect(find.descendant(of: calculator, matching: find.text(shown)), findsOneWidget);
        await confirmCalculator(tester);
        expect(inSection(find.text(shown)), findsOneWidget);
        expect(saveButton, findsNothing);
      });
    });
  }

  group('while it is being deleted', () {
    late _DeletingTransactionsProvider deleting;
    setUp(() => deleting = _DeletingTransactionsProvider());

    Future<void> startDeleting(WidgetTester tester) async {
      respond = (_) => http.Response('{"error":"not_found","message":"Transaction is not split"}', 404);
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      expect(find.byType(BusySpinner), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await pumpAnimations(tester);
    }

    testWidgets('the page shows it, cannot be saved, and stays when it fails', (tester) async {
      await onPage(tester, transactions: deleting, () async {
        await tester.enterText(nameField, 'Butcher');
        await startDeleting(tester);
        expect(find.byType(BusySpinner), findsOneWidget);
        expect(tester.widget<FloatingActionButton>(saveButton).onPressed, isNull);
        expect(find.text('Save'), findsOneWidget);

        deleting.answer.complete(false);
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsOneWidget);
        expect(page, findsOneWidget);
        expect(tester.widget<FloatingActionButton>(saveButton).onPressed, isNotNull);
      });
    });

    testWidgets('leaving closes nothing else', (tester) async {
      await onPage(tester, transactions: deleting, () async {
        await startDeleting(tester);
        await tester.pageBack();
        await tester.pump();
        deleting.answer.complete(true);
        await tester.pumpAndSettle();
        expect(find.text('List'), findsOneWidget);
        expect(find.byType(SnackBar), findsOneWidget);
      });
    });
  });

  testWidgets('tapping save twice sends once', (tester) async {
    final answer = Completer<http.Response>();
    respond = (_) => answer.future;
    await onPage(tester, () async {
      await enterAmount(tester, '20');
      await tester.pump();
      await tester.tap(saveButton);
      await tester.tap(saveButton);
      await tester.pump();
      expect(patches(), hasLength(1));

      answer.complete(jsonResponse(transactionJson(amountDecimal: '20.0')));
      await tester.pumpAndSettle();
      expect(patches(), hasLength(1));
      expect(page, findsNothing);
    });
  });

  testWidgets('leaving while it saves still says how it went and closes nothing else',
      (tester) async {
    final answer = Completer<http.Response>();
    respond = (_) => answer.future;
    await onPage(tester, () async {
      await enterAmount(tester, '20');
      await tester.pump();
      await tester.tap(saveButton);
      await tester.pump();
      await tester.pageBack();
      // The page is still mounted while it closes
      await tester.pump(const Duration(milliseconds: 50));

      answer.complete(jsonResponse(transactionJson(amountDecimal: '20.0')));
      await tester.pumpAndSettle();

      expect(find.text(_strings.saved), findsOneWidget);
      expect(find.text('List'), findsOneWidget);
    });
  });

  testWidgets('leaving asks only when something was edited', (tester) async {
    await onPage(tester, () async {
      await tester.enterText(nameField, 'Bakery ');
      await tester.pump();
      await expectNoQuestionBeforeLeaving(tester, page);

      for (final edit in [
        () => tester.enterText(nameField, 'Butcher'),
        () => enterAmount(tester, '20'),
      ]) {
        await tester.tap(find.text('List'));
        await tester.pumpAndSettle();
        await edit();
        await tester.pump();
        await expectQuestionBeforeLeaving(tester, page);
      }
      expect(requests, isEmpty);
    });
  });

  testWidgets('a refused edit stays on the page', (tester) async {
    respond = (_) => jsonResponse({'error': 'forbidden', 'message': 'No'}, 403);
    await onPage(tester, () async {
      await enterAmount(tester, '20');
      await tester.pump();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(find.textContaining('shared with you'), findsOneWidget);
      expect(inSection(find.text('€20.00')), findsOneWidget);
      await expectQuestionBeforeLeaving(tester, page);
    });
  });

  testWidgets('an edited amount blocks merging a pending transaction', (tester) async {
    addTearDown(() => recordMeta(manualOrigin));
    recordMeta({...manualOrigin, 'pending': true});
    await onPage(tester, () async {
      await toggleMore(tester);
      await enterAmount(tester, '20');
      await tapControl(tester, find.text('Find the booking'));
      await tester.pump();

      expect(find.textContaining('You have unsaved changes'), findsOneWidget);
    });
  });

  testWidgets('an edited amount blocks matching a transfer and splitting', (tester) async {
    await onPage(tester, () async {
      await toggleMore(tester);
      await enterAmount(tester, '20');
      for (final action in ['Match transfer', 'Split transaction']) {
        final button = find.widgetWithText(SureButton, action);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pump();
        expect(find.text(_strings.unsavedEdits), findsOneWidget, reason: action);
        ScaffoldMessenger.of(tester.element(page)).clearSnackBars();
        await tester.pumpAndSettle();
      }

      expect(page, findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(requests, isEmpty);
    });
  });

  testWidgets('an excluded transaction cannot be split', (tester) async {
    addTearDown(() => recordMeta(manualOrigin));
    final split = find.widgetWithText(SureButton, 'Split transaction');
    await onPage(tester, () async {
      await toggleMore(tester);
      expect(split, findsOneWidget);

      recordMeta({...manualOrigin, 'excluded': true});
      tester.element(find.byType(TransactionSplitSection)).markNeedsBuild();
      await tester.pumpAndSettle();
      expect(split, findsNothing);
    });
  });

  testWidgets('a match found by a sync while editing is explained on the page', (tester) async {
    await onPage(tester, () async {
      await enterAmount(tester, '20');
      recordMeta({
        ...manualOrigin,
        'transfer': {'id': 't1', 'status': 'pending'},
      });
      await tester.pump();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(patches(), isEmpty);
      expect(page, findsOneWidget);
      expect(find.textContaining(_strings.maybePartOfTransfer), findsOneWidget);
      expect(inSection(find.text('-€12.50')), findsOneWidget);

      ScaffoldMessenger.of(tester.element(page)).clearSnackBars();
      await tester.pumpAndSettle();
      await expectLockReason(tester, _strings.maybePartOfTransfer);
    });
  });

  testWidgets('what the bank reported is shown with the reason', (tester) async {
    recordMeta(bankOrigin);
    await onPage(tester, () async {
      await expectLockReason(tester, _strings.fromBank);
      expect(amountButton, findsNothing);
      expect(find.text('Income'), findsNothing);
      expect(inSection(find.text('-€12.50')), findsOneWidget);

      expect(saveButton, findsNothing);
      await tester.enterText(notesField, 'Rolls');
      await tester.pump();
      expect(saveButton, findsOneWidget);

      await tester.tap(find.text('Nov 15, 2026'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsNothing);
    });
  });

  testWidgets('one side of a transfer keeps its amount, but not its date', (tester) async {
    recordMeta({
      ...manualOrigin,
      'kind': 'funds_movement',
      'transfer': {'id': 't1', 'status': 'confirmed'},
    });
    await onPage(tester, () async {
      await expectLockReason(tester, _strings.partOfTransfer);
      expect(amountButton, findsNothing);

      await tester.tap(find.text('Nov 15, 2026'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
    });
  });

  testWidgets('asks the server where an older cached transaction comes from', (tester) async {
    recordMeta({});
    respond = (_) => jsonResponse({'error': 'boom'}, 500);
    await onPage(tester, () async {
      expect(find.text(_strings.originUnknown), findsOneWidget);
      expect(amountButton, findsNothing);

      respond = (_) => jsonResponse(transactionJson());
      await tester.tap(find.text(_strings.tryAgain));
      await tester.pumpAndSettle();
      expect(find.text(_strings.originUnknown), findsNothing);
      expect(amountButton, findsOneWidget);
    });
  });

  testWidgets('a hidden amount shows only while it is edited', (tester) async {
    await onPage(tester, hideAmounts: true, () async {
      expect(inSection(find.text('€••••')), findsOneWidget);
      expect(find.textContaining('12.50'), findsNothing);

      await tester.tap(amountButton);
      await tester.pumpAndSettle();
      expect(find.descendant(of: calculator, matching: find.text('€12.50')), findsOneWidget);

      await typeOnCalculator(tester, '20');
      await confirmCalculator(tester);
      expect(inSection(find.text('€••••')), findsOneWidget);
      expect(find.textContaining('20'), findsOneWidget, reason: 'Only the year of the date');
    });
  });

  testWidgets('the calculator opens beside the icon and changes nothing when dismissed',
      (tester) async {
    await onPage(tester, () async {
      final categoryName = find.descendant(
        of: find.byType(TransactionColorBlock),
        matching: find.text('Current category'),
      );
      await tester.tap(categoryName);
      await tester.pumpAndSettle();
      await typeOnCalculator(tester, '20');
      await tapBesideSheet(tester);
      await tester.pumpAndSettle();
      expect(calculator, findsNothing);
      expect(inSection(find.text('€12.50')), findsOneWidget);
      expect(saveButton, findsNothing);
    });
  });

  testWidgets('going on from the amount and undoing that leaves nothing to save', (tester) async {
    await onPage(tester, () async {
      await enterAmount(tester, '+7.50');
      expect(inSection(find.text('€20.00')), findsOneWidget);
      expect(saveButton, findsOneWidget);

      await enterAmount(tester, '−7.5');
      expect(inSection(find.text('€12.50')), findsOneWidget);
      expect(saveButton, findsNothing);
    });
  });

  testWidgets('a screen reader and a keyboard change the amount on one button', (tester) async {
    final semantics = tester.ensureSemantics();
    await onPage(tester, () async {
      final button = find.semantics.byLabel(RegExp('^Change amount\n€12.50'));
      expect(
        button.evaluate().single,
        containsSemantics(isButton: true, hasTapAction: true),
      );

      Focus.of(tester.element(inSection(find.text('€12.50')))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(calculator, findsOneWidget);
    });
    semantics.dispose();
  });

  testWidgets('a hidden amount that is locked is masked', (tester) async {
    recordMeta(bankOrigin);
    await onPage(tester, hideAmounts: true, () async {
      expect(inSection(find.textContaining('12.50')), findsNothing);
      expect(inSection(find.text('-€••••')), findsOneWidget);
    });
  });
}
