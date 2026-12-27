import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_colors.dart';
import 'package:sure_mobile/fork/category_tile.dart';
import 'package:sure_mobile/fork/managed_merchant.dart';
import 'package:sure_mobile/fork/merchant_cache.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/tag_cache.dart';
import 'package:sure_mobile/fork/transaction_color_block.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/models/transaction_split.dart';
import 'package:sure_mobile/models/transaction_tag.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/providers/tags_provider.dart';
import 'package:sure_mobile/providers/transaction_splits_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/screens/transaction_edit_screen.dart';
import 'package:sure_mobile/services/transaction_splits_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_button.dart';

import '../support/category_creation.dart';
import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/feedback.dart';
import '../support/tag_fakes.dart';
import '../support/taps.dart';
import '../support/transaction_edit_fixtures.dart';
import '../support/transaction_page.dart';
import 'support/app_fonts.dart';
import 'support/transfer_fixtures.dart'
    show FakeAccountsProvider, FakeAuthProvider, account, transferDetailsJson;

const _phone = Size(412, 915);

final _food = models.Category(id: 'food', name: 'Food', color: '#4da568', icon: 'utensils');
final _bakery = models.Category(id: 'bakery', name: 'Bakeries', color: '#4da568', parent: _food);
final _market = models.Category(id: 'market', name: 'Markets', color: '#4da568', parent: _food);
final _rent = models.Category(id: 'rent', name: 'Rent', color: '#6471eb', icon: 'home');

void main() {
  late List<http.Request> requests;
  late FutureOr<http.Response> Function(http.Request request) respond;
  late TransactionSplitsProvider splits;

  setUpAll(loadAppFonts);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
    Session.reset();
    await MerchantCache.instance.replace(const [
      ManagedMerchant(id: 'm1', name: 'REWE'),
      ManagedMerchant(id: 'm2', name: 'Aldi'),
    ]);
    await TagCache.instance.replace([
      TransactionTag(id: 't1', name: 'Trip'),
      TransactionTag(id: 't2', name: 'Gift'),
    ]);
    requests = [];
    respond = (_) => jsonResponse({'error': 'boom'}, 500);
  });

  Future<void> onPage(
    WidgetTester tester,
    Future<void> Function() body, {
    required Map<String, Object?> meta,
    OfflineTransaction? transaction,
    TransactionSplit? split,
    List<models.Category>? categories,
    String accountId = 'checking',
    bool hideAmounts = false,
    Size size = _phone,
    double textScale = 1,
    ThemeData? theme,
    bool settles = true,
  }) {
    recordMeta(meta);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = MockClient((request) async {
      // Asked for whenever the page opens, and tested with its section
      if (request.url.path.endsWith('/transactions/tx/details')) return http.Response('', 404);
      requests.add(request);
      return respond(request);
    });
    splits = TransactionSplitsProvider(service: TransactionSplitsService(client: client));
    if (split != null) splits.remember(split);
    final categoriesProvider = FakeCategoriesProvider([])
      ..categories = categories ?? [_food, _bakery, _market, _rent];

    return http.runWithClient(() async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: FakeAuthProvider()),
            ChangeNotifierProvider<AccountsProvider>.value(
              value: FakeAccountsProvider([account(accountId)]),
            ),
            ChangeNotifierProvider<CategoriesProvider>.value(value: categoriesProvider),
            ChangeNotifierProvider<TagsProvider>.value(value: FakeTagsProvider([])),
            ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hideAmounts)),
            ChangeNotifierProvider<TransactionsProvider>.value(
              value: FakeTransactionsProvider([]),
            ),
            ChangeNotifierProvider.value(value: splits),
          ],
          child: MaterialApp(
            theme: theme ?? SureTheme.light,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child ?? const SizedBox.shrink(),
            ),
            home: TransactionEditScreen(transaction: transaction ?? cachedTransaction()),
          ),
        ),
      );
      await (settles ? tester.pumpAndSettle() : pumpAnimations(tester));
      await body();
    }, () => client);
  }

  Finder inBlock(Finder matching) =>
      find.descendant(of: find.byType(TransactionColorBlock), matching: matching);
  Finder labelField(String label) => find.widgetWithText(RecurringTapField, label);
  final saveButton = find.byType(FloatingActionButton);
  final moreToggle = find.widgetWithText(ListTile, 'More');
  Iterable<http.Request> patches() => requests.where((request) => request.method == 'PATCH');
  Object? sentTransaction() => (jsonDecode(patches().single.body) as Map)['transaction'];

  Future<void> save(WidgetTester tester) async {
    respond = (_) => jsonResponse(transactionJson());
    await tester.pump();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
  }

  group('a bank transaction', () {
    const meta = {...bankOrigin, 'kind': 'standard'};

    for (final (mode, theme) in [('light', SureTheme.light), ('dark', SureTheme.dark)]) {
      testWidgets('shows what can be edited without scrolling in $mode mode', (tester) async {
        await onPage(tester, meta: meta, theme: theme, () async {
          expect(inBlock(find.text('-€12.50')), findsOneWidget);
          expect(inBlock(find.text('Food')), findsOneWidget);
          expect(find.text('Account checking'), findsOneWidget);
          for (final field in [labelField('Merchant'), labelField('Tags'), notesField]) {
            expect(field.hitTestable(), findsOneWidget);
          }
          expect(amountButton, findsNothing);
          expect(saveButton, findsNothing);
          expect(find.text('Mark as recurring'), findsNothing);
          expect(find.text('Split · Match transfer · Recurring'), findsOneWidget);
        });
      });
    }

    testWidgets('gets another category from the sheet', (tester) async {
      await onPage(tester, meta: meta, () async {
        await tester.tapAt(tester.getCenter(inBlock(find.text('Food'))));
        await tester.pumpAndSettle();
        await tapControl(tester, 
          find.descendant(of: find.byType(BottomSheet), matching: find.text('Rent')),
        );
        await tester.pumpAndSettle();
        expect(inBlock(find.text('Rent')), findsOneWidget);
        expect(find.byType(ChoiceChip), findsNothing);

        await save(tester);
        expect(sentTransaction(), {'category_id': 'rent'});
      });
    });

    testWidgets('gets a subcategory just created in the sheet from the chips', (tester) async {
      await onPage(tester, meta: meta, () async {
        await tester.tapAt(tester.getCenter(inBlock(find.text('Food'))));
        await tester.pumpAndSettle();
        await createCategoryInSheet(
          tester,
          models.Category(id: 'butcher', name: 'Butchers', parent: _food),
        );
        final foodTile = find.widgetWithText(CategoryTile, 'Food');
        await tester.tap(foodTile);
        await tester.pumpAndSettle();
        await tester.tap(foodTile.last);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ChoiceChip, 'Butchers'));
        await tester.pump();
        expect(inBlock(find.text('Food > Butchers')), findsOneWidget);
      });
    });

    testWidgets('gets a subcategory from the chips, and its parent back', (tester) async {
      await onPage(tester, meta: meta, () async {
        await tester.tap(find.widgetWithText(ChoiceChip, 'Markets'));
        await tester.pump();
        expect(inBlock(find.text('Food > Markets')), findsOneWidget);
        expect(saveButton, findsOneWidget);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Markets'));
        await tester.pump();
        expect(inBlock(find.text('Food')), findsOneWidget);
        expect(saveButton, findsNothing);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Bakeries'));
        await save(tester);
        expect(sentTransaction(), {'category_id': 'bakery'});
      });
    });

    testWidgets('gets merchant and tags from their sheets', (tester) async {
      await onPage(tester, meta: meta, () async {
        expect(requests, isEmpty);
        await tester.tap(labelField('Merchant'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('REWE'));
        await tester.pumpAndSettle();
        await tester.tap(labelField('Tags'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Trip'));
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(find.text('REWE'), findsOneWidget);
        expect(find.text('Trip'), findsOneWidget);

        await save(tester);
        expect(sentTransaction(), {
          'merchant_id': 'm1',
          'tag_ids': ['t1'],
        });
      });
    });

    testWidgets('fits a small phone with large text', (tester) async {
      await onPage(tester, meta: meta, size: const Size(320, 640), textScale: 2, () async {
        await toggleMore(tester);
        expect(tester.takeException(), isNull);
      });
    });
  });

  testWidgets('one entered by hand has amount, type and date to edit', (tester) async {
    await onPage(tester, meta: {...manualOrigin, 'kind': 'standard'}, () async {
      expect(amountButton.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Why is this locked?'), findsNothing);
      await tester.tap(find.text('Income'));
      await save(tester);
      expect(sentTransaction(), {'nature': 'income', 'user_modified': true});
    });
  });

  testWidgets('another type can be saved until it is changed back', (tester) async {
    await onPage(tester, meta: {...manualOrigin, 'kind': 'standard'}, () async {
      expect(saveButton, findsNothing);
      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();
      expect(saveButton, findsOneWidget);

      await tester.tap(find.text('Expense'));
      await tester.pumpAndSettle();
      expect(saveButton, findsNothing);
    });
  });

  testWidgets('the type is announced as disabled while it saves', (tester) async {
    final semantics = tester.ensureSemantics();
    final answer = Completer<http.Response>();
    await onPage(tester, meta: {...manualOrigin, 'kind': 'standard'}, () async {
      Matcher isEnabled(bool enabled) =>
          containsSemantics(hasEnabledState: true, isEnabled: enabled);
      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.text('Expense')), isEnabled(true));

      respond = (_) => answer.future;
      await tester.tap(saveButton);
      await pumpAnimations(tester);
      expect(patches(), hasLength(1));
      expect(tester.getSemantics(find.text('Expense')), isEnabled(false));

      answer.complete(jsonResponse({'error': 'forbidden'}, 403));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.text('Expense')), isEnabled(true));
    });
    semantics.dispose();
  });

  testWidgets('a locked amount is readable on a light category in dark mode', (tester) async {
    final light = models.Category(id: 'food', name: 'Food', color: '#ffff00');
    await onPage(
      tester,
      meta: bankOrigin,
      categories: [light],
      theme: SureTheme.dark,
      () async {
        final fill = tester.widget<DecoratedBox>(inBlock(find.byType(DecoratedBox)).first);
        final fillColor = (fill.decoration as BoxDecoration).color;
        final amountColor = tester.widget<Text>(inBlock(find.text('-€12.50'))).style?.color;
        expect(
          contrastRatio(
            amountColor ?? Colors.transparent,
            fillColor ?? Colors.transparent,
          ),
          greaterThanOrEqualTo(4.5),
        );
      },
    );
  });

  testWidgets('an unknown account is left out', (tester) async {
    await onPage(tester, meta: bankOrigin, accountId: 'other', () async {
      expect(find.textContaining('Account'), findsNothing);
      expect(find.text('·'), findsNothing);
    });
  });

  testWidgets('a category missing in the list keeps its place', (tester) async {
    await onPage(tester, meta: bankOrigin, categories: [_rent], () async {
      expect(inBlock(find.text('Current category')), findsOneWidget);
      await tester.enterText(notesField, 'Rolls');
      await save(tester);
      expect(sentTransaction(), {'notes': 'Rolls'});
    });
  });

  testWidgets('hidden amounts are masked, a split included', (tester) async {
    await onPage(tester, meta: bankOrigin, split: _split(), hideAmounts: true, () async {
      expect(inBlock(find.text('-€••••')), findsOneWidget);
      expect(find.textContaining('12.50'), findsNothing);
    });
  });

  testWidgets('a split transaction shows its parts without unfolding', (tester) async {
    await onPage(
      tester,
      meta: {...manualOrigin, 'kind': 'standard', 'split_parent': true},
      transaction: cachedTransaction(splitParent: true),
      split: _split(),
      () async {
        expect(find.text('Rolls'), findsOneWidget);
        expect(amountButton, findsNothing);
        expect(tester.widget<TextFormField>(nameField).enabled, isTrue);
      },
    );
  });

  testWidgets('a part of a split says why it is locked and offers nothing to fold', (tester) async {
    await onPage(
      tester,
      meta: {...manualOrigin, 'kind': 'standard'},
      split: _split(parentId: 'parent', childId: 'tx'),
      () async {
        final notice = find.textContaining("Split entries can't be edited directly");
        expect(notice.hitTestable(), findsOneWidget);
        expect(tester.getTopLeft(notice).dy, lessThan(tester.getTopLeft(notesField).dy));
        expect(find.text('Rolls'), findsOneWidget);
        expect(moreToggle, findsNothing);
        expect(find.byType(ChoiceChip), findsNothing);

        await tester.tap(inBlock(find.text('Food')), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
      },
    );
  });

  testWidgets('a failed split lookup can be repeated without unfolding', (tester) async {
    final unflagged = OfflineTransaction(
      id: 'tx',
      localId: 'local',
      accountId: 'checking',
      name: 'Bakery',
      date: '2026-11-15',
      amount: '€12.50',
      currency: 'EUR',
      nature: 'expense',
      syncStatus: SyncStatus.synced,
    );
    await onPage(tester, meta: bankOrigin, transaction: unflagged, () async {
      expect(find.byKey(const Key('split-retry')), findsOneWidget);

      respond = (_) => jsonResponse({'error': 'not_found', 'message': 'Transaction is not split'}, 404);
      await tester.ensureVisible(find.byKey(const Key('split-retry')));
      await tester.tap(find.byKey(const Key('split-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('split-retry')), findsNothing);
      expect(find.textContaining('Split · '), findsOneWidget);
    });
  });

  testWidgets('a confirmed transfer shows both sides without unfolding', (tester) async {
    respond = (_) => jsonResponse(transferDetailsJson(id: 't1'));
    await onPage(
      tester,
      meta: {
        ...manualOrigin,
        'kind': 'funds_movement',
        'transfer': {'id': 't1', 'status': 'confirmed'},
      },
      () async {
        expect(find.textContaining('Savings'), findsOneWidget);
        expect(find.textContaining('Match transfer'), findsNothing);
      },
    );
  });

  testWidgets('a possible transfer is above the fields until it is dismissed', (tester) async {
    await onPage(
      tester,
      meta: {...bankOrigin, 'kind': 'standard', 'transfer_hint': true},
      () async {
        final dismiss = find.widgetWithText(SureButton, 'Not a transfer');
        expect(dismiss.hitTestable(), findsOneWidget);
        expect(tester.getTopLeft(dismiss).dy, lessThan(tester.getTopLeft(notesField).dy));
        expect(find.text('Split · Recurring'), findsOneWidget);

        await tester.enterText(notesField, 'Rolls');
        respond = (_) => jsonResponse({...transactionJson(origin: bankOrigin), 'transfer': null});
        await tester.tap(dismiss);
        await tester.pumpAndSettle();
        expect(find.text('Match transfer'), findsNothing);
        expect(find.text('Split · Match transfer · Recurring'), findsOneWidget);
        expect(find.text('Rolls'), findsOneWidget);
      },
    );
  });

  testWidgets('a possible duplicate is above the fields until it is resolved', (tester) async {
    final answer = Completer<http.Response>();
    respond = (_) => answer.future;
    await onPage(
      tester,
      meta: {...bankOrigin, 'pending': true, 'possible_duplicate': true},
      settles: false,
      () async {
        final notice = find.text('Possible duplicate detected');
        expect(notice.hitTestable(), findsOneWidget);
        expect(tester.getTopLeft(notice).dy, lessThan(tester.getTopLeft(notesField).dy));

        answer.complete(
          jsonResponse({
            'transaction': _side('tx', 'Bakery'),
            'suggestion': null,
            'candidates': <Object>[],
          }),
        );
        await tester.pumpAndSettle();
        expect(notice, findsNothing);
        expect(find.text('Find the booking'), findsNothing);
        expect(find.textContaining('Find the booking'), findsOneWidget);
      },
    );
  });

  testWidgets('one not yet uploaded says so and can only be read', (tester) async {
    final unsynced = OfflineTransaction(
      localId: 'local',
      accountId: 'checking',
      name: 'Bakery',
      date: '2026-11-15',
      amount: '12.5',
      currency: 'EUR',
      nature: 'expense',
      syncStatus: SyncStatus.pending,
    );
    await onPage(tester, meta: const {}, transaction: unsynced, () async {
      expect(find.textContaining('Only synced transactions').hitTestable(), findsOneWidget);
      expect(inBlock(find.text('-€12.50')), findsOneWidget);
      expect(inBlock(find.text('No category')), findsOneWidget);
      expect(tester.widget<TextFormField>(nameField).enabled, isFalse);
      expect(tester.widget<RecurringTapField>(labelField('Tags')).onTap, isNull);
      expect(moreToggle, findsNothing);
      expect(find.byTooltip('Delete'), findsNothing);
    });
  });

  testWidgets('after a failed save the old state can be saved again', (tester) async {
    await onPage(tester, meta: bankOrigin, () async {
      respond = (_) => throw http.ClientException('reset');
      await tester.enterText(nameField, 'Butcher');
      await tester.pump();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      requests.clear();

      await tester.enterText(nameField, 'Bakery');
      await save(tester);
      expect(sentTransaction(), {'name': 'Bakery'});
    });
  });

  for (final (outcome, answer) in <(String, http.Response Function())>[
    ('never reached the server', () => throw const SocketException('Failed host lookup')),
    ('was refused', () => jsonResponse({'error': 'forbidden'}, 403)),
  ]) {
    testWidgets('after a save that $outcome, undoing the edit leaves nothing to save',
        (tester) async {
      await onPage(tester, meta: bankOrigin, () async {
        respond = (_) => answer();
        await tester.enterText(nameField, 'Butcher');
        await tester.pump();
        await tester.tap(saveButton);
        await tester.pumpAndSettle();
        expect(patches(), hasLength(1));
        expect(saveButton, findsOneWidget);

        await tester.enterText(nameField, 'Bakery');
        await tester.pump();
        expect(saveButton, findsNothing);
      });
    });
  }

  group('with the keyboard open', () {
    void openKeyboard(WidgetTester tester, {double height = 330}) {
      tester.view.viewInsets = FakeViewPadding(bottom: height);
    }

    for (final (lines, typed) in [
      ('one line', 'Rolls'),
      ('several lines', 'One\nTwo\nThree\nFour\nFive\nSix\nSeven'),
    ]) {
      testWidgets('the save button covers no field with $lines of notes', (tester) async {
        await onPage(tester, meta: {...bankOrigin, 'kind': 'standard'}, () async {
          await tester.showKeyboard(notesField);
          openKeyboard(tester);
          await tester.pumpAndSettle();
          await tester.enterText(notesField, typed);
          await tester.pumpAndSettle();

          final save = tester.getRect(saveButton);
          final visiblePage = tester.getRect(find.byType(SingleChildScrollView).first);
          expect(save.bottom, lessThan(_phone.height - 330));
          expect(visiblePage.overlaps(save), isFalse);
          expect(tester.getRect(notesField).overlaps(save), isFalse);
          expect(notesField.hitTestable(), findsOneWidget);
        });
      });
    }

    testWidgets('a phone on its side shows the field, and the button afterwards', (tester) async {
      await onPage(tester, meta: bankOrigin, size: const Size(800, 360), () async {
        await tester.showKeyboard(notesField);
        openKeyboard(tester, height: 180);
        await tester.pumpAndSettle();
        await tester.enterText(notesField, 'Rolls');
        await tester.pumpAndSettle();
        expect(notesField.hitTestable(), findsOneWidget);
        expect(saveButton, findsNothing);

        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(saveButton, findsOneWidget);
      });
    });
  });

  testWidgets('the selected subcategory is in view, without moving the page', (tester) async {
    final many = [
      for (var index = 10; index < 25; index++)
        models.Category(id: 'sub$index', name: 'Subcategory $index', parent: _food),
    ];
    final transaction = cachedTransaction().copyWith(categoryId: 'sub24');
    await onPage(
      tester,
      meta: bankOrigin,
      transaction: transaction,
      categories: [_food, ...many],
      () async {
        final chip = tester.getRect(find.widgetWithText(ChoiceChip, 'Subcategory 24'));
        expect(chip.left, greaterThanOrEqualTo(0));
        expect(chip.right, lessThanOrEqualTo(_phone.width));
        final page = tester.state<ScrollableState>(find.byType(Scrollable).first);
        expect(page.position.pixels, 0);
      },
    );
  });

  group('once the server says where a transaction comes from', () {
    late Completer<http.Response> origin;
    late http.Response Function(http.Request request) answerOthers;

    setUp(() {
      answerOthers = (_) => jsonResponse({'error': 'boom'}, 500);
      respond = (request) {
        if (request.url.path == '/api/v1/transactions/tx') return origin.future;
        return answerOthers(request);
      };
    });

    Future<void> onCheckedPage(
      WidgetTester tester,
      Map<String, Object?> found,
      Future<void> Function() body,
    ) {
      // Created in the test, as only its own zone completes it in fake time
      origin = Completer();
      return onPage(tester, meta: const {}, settles: false, () async {
        await tester.enterText(notesField, 'Rolls');
        origin.complete(jsonResponse({...transactionJson(origin: bankOrigin), ...found}));
        await tester.pumpAndSettle();
        await body();
        expect(find.text('Rolls'), findsOneWidget);
        expect(saveButton, findsOneWidget);
      });
    }

    testWidgets('a possible transfer appears', (tester) async {
      await onCheckedPage(tester, {'transfer_hint': true}, () async {
        expect(find.text('Not a transfer'), findsOneWidget);
      });
    });

    testWidgets('an automatic match appears', (tester) async {
      await onCheckedPage(
        tester,
        {
          'transfer': {'id': 't1', 'status': 'pending'},
        },
        () async {
          expect(find.text('Confirm'), findsOneWidget);
          expect(find.text('Reject'), findsOneWidget);
        },
      );
    });

    testWidgets('both sides of a transfer appear', (tester) async {
      answerOthers = (_) => jsonResponse(transferDetailsJson(id: 't1'));
      await onCheckedPage(
        tester,
        {
          'kind': 'funds_movement',
          'transfer': {'id': 't1', 'status': 'confirmed'},
        },
        () async => expect(find.textContaining('Savings'), findsOneWidget),
      );
    });

    testWidgets('a possible duplicate appears', (tester) async {
      answerOthers = (_) => jsonResponse({
            'transaction': _side('tx', 'Bakery'),
            'can_merge': true,
            'can_dismiss': true,
            'suggestion': _side('booked', 'BAKERY GMBH'),
            'candidates': <Object>[],
          });
      await onCheckedPage(tester, {'pending': true, 'possible_duplicate': true}, () async {
        expect(find.text('Possible duplicate detected'), findsOneWidget);
        expect(find.text('BAKERY GMBH'), findsOneWidget);
      });
    });
  });
}

TransactionSplit _split({String parentId = 'tx', String childId = 'child'}) =>
    TransactionSplit.fromJson({
      'transaction_id': parentId,
      'amount_decimal': '12.5',
      'currency': 'EUR',
      'children': [
        {
          ...transactionJson(name: 'Rolls'),
          'id': childId,
          'split_child': true,
        },
      ],
    });

Map<String, Object?> _side(String id, String name) =>
    {'id': id, 'name': name, 'date': '2026-11-15', 'amount_cents': 1250, 'currency': 'EUR'};
