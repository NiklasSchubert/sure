import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/transfer_details_section.dart';
import 'package:sure_mobile/fork/transfer_service.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/models/transaction_tag.dart';
import 'package:sure_mobile/providers/tags_provider.dart';

import '../support/category_fakes.dart';
import '../support/tag_fakes.dart';
import '../support/taps.dart';
import '../support/unsaved_edits.dart';
import 'support/transfer_fixtures.dart';

typedef _Respond = FutureOr<http.Response> Function(http.Request request);

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

final _gone = _json({'error': 'record_not_found', 'message': 'Not found'}, 404);
final _removal = _json({
  'transactions': [transactionJson('transfer-out')],
  'removed_transaction_ids': ['transfer-fee'],
});

void main() {
  late List<http.Request> requests;
  late RecordingTransferPublisher publisher;
  late RecordingRecalculations recalculations;
  late bool hasUnsavedEdits;
  late FakeAuthProvider auth;
  late FakeConnectivity connectivity;
  late int changedCount;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    requests = [];
    publisher = RecordingTransferPublisher();
    recalculations = RecordingRecalculations();
    hasUnsavedEdits = false;
    auth = FakeAuthProvider();
    connectivity = FakeConnectivity();
    changedCount = 0;
  });

  Iterable<String> writes() => requests
      .where((request) => request.method != 'GET')
      .map((request) => '${request.method} ${request.url.path}');

  Future<void> openPage(
    WidgetTester tester,
    _Respond respond, {
    String transactionId = 'transfer-out',
    bool hidesAmounts = false,
  }) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final service = TransferService(
      client: MockClient((request) async {
        requests.add(request);
        return respond(request);
      }),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<ConnectivityService?>.value(value: connectivity),
          ChangeNotifierProvider<CategoriesProvider>.value(
            value: FakeCategoriesProvider([])
              ..categories = [models.Category(id: 'housing', name: 'Housing')],
          ),
          ChangeNotifierProvider<TagsProvider>.value(
            value: FakeTagsProvider([])
              ..hasFetched = true
              ..tags = [TransactionTag(id: 'trip', name: 'Trip')],
          ),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hidesAmounts)),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => Scaffold(
                      appBar: AppBar(title: const Text('page')),
                      body: SingleChildScrollView(
                        child: TransferDetailsSection(
                          transactionId: transactionId,
                          transferId: 'transfer',
                          onTransactionChanged: () {
                            changedCount++;
                            Navigator.of(context).pop();
                          },
                          service: service,
                          publisher: publisher,
                          recalculations: recalculations,
                          hasUnsavedEdits: () => hasUnsavedEdits,
                        ),
                      ),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> remove(WidgetTester tester) async {
    await tapControl(tester, find.text('Remove transfer'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Remove transfer'));
    await tester.pumpAndSettle();
  }

  _Respond answering(Map<String, dynamic> details, {_Respond? onWrite}) =>
      (request) => request.method == 'GET' ? _json(details) : onWrite!(request);

  testWidgets('shows both sides, the fee and the notes', (tester) async {
    await openPage(tester, answering(transferDetailsJson(hasFee: true, notes: 'Rainy day')));

    expect(find.text('From: Checking'), findsOneWidget);
    expect(find.text('To: Savings'), findsOneWidget);
    expect(find.text('-€100.00'), findsOneWidget);
    expect(find.text('€100.00'), findsOneWidget);
    expect(find.text('-€1.50'), findsOneWidget);
    expect(find.text('Rainy day'), findsOneWidget);
    expect(find.text('Category'), findsNothing);
  });

  testWidgets('hides amounts, also in the question', (tester) async {
    await openPage(tester, answering(transferDetailsJson()), hidesAmounts: true);
    await tapControl(tester, find.text('Remove transfer'));
    await tester.pumpAndSettle();

    expect(find.textContaining('100'), findsNothing);
    expect(find.text('-€••••'), findsNWidgets(2));
  });

  group('marking as recurring', () {
    final details = transferDetailsJson(canMarkAsRecurring: true);
    final markButton = find.text('Mark as recurring');

    testWidgets('is offered only when the server allows it', (tester) async {
      await openPage(tester, answering(transferDetailsJson()));

      expect(find.text('Remove transfer'), findsOneWidget);
      expect(markButton, findsNothing);
    });

    for (final (status, message) in [
      (201, 'Marked as recurring'),
      (409, 'Already recurring'),
    ]) {
      testWidgets('an answer of $status leaves it recurring', (tester) async {
        await openPage(
          tester,
          answering(details, onWrite: (_) => _json({'error': 'conflict'}, status)),
        );
        await tapControl(tester, markButton);
        await tester.pumpAndSettle();

        expect(writes(), ['POST /api/v1/transfers/transfer/mark_as_recurring']);
        expect(find.descendant(of: find.byType(SnackBar), matching: find.text(message)), findsOneWidget);
        expect(markButton, findsNothing);
        expect(changedCount, 0);
      });
    }

    testWidgets('can be tried again after the server refused', (tester) async {
      await openPage(
        tester,
        answering(
          details,
          onWrite: (_) => _json({'error': 'recurring_disabled', 'message': 'Switched off'}, 403),
        ),
      );
      await tapControl(tester, markButton);
      await tester.pumpAndSettle();

      expect(find.text('Switched off'), findsOneWidget);
      expect(markButton, findsOneWidget);
    });

    testWidgets('sends nothing while offline', (tester) async {
      await openPage(tester, answering(details));
      connectivity.isOnline = false;
      await tapControl(tester, markButton);
      await tester.pumpAndSettle();

      expect(writes(), isEmpty);
      expect(find.text('No connection to the server'), findsOneWidget);
    });
  });

  testWidgets('offers only what the user may do', (tester) async {
    await openPage(
      tester,
      answering(
        transferDetailsJson(
          hidesInflow: true,
          canUpdate: false,
          canUpdateTags: false,
          canRemove: false,
        ),
      ),
    );

    expect(find.text('In an account that is not shared with you'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Remove transfer'), findsNothing);
    expect(find.textContaining('You need write access'), findsOneWidget);
  });

  testWidgets('a failed load can be tried again', (tester) async {
    var isOnline = false;
    await openPage(
      tester,
      (_) => isOnline ? _json(transferDetailsJson()) : throw http.ClientException('offline'),
    );
    expect(find.text('No connection to the server'), findsOneWidget);

    isOnline = true;
    await tapControl(tester, find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('From: Checking'), findsOneWidget);
  });

  testWidgets('a server without the endpoint gives a clear message', (tester) async {
    await openPage(tester, (_) => _json({'status': 404, 'error': 'Not Found'}, 404));

    expect(find.text("Your server can't do this yet. Update it first."), findsOneWidget);
    expect(publisher.calls, isEmpty);
  });

  testWidgets('a transfer removed elsewhere is published, the page stays', (tester) async {
    await openPage(tester, (_) => _gone);

    expect(find.text('This transfer no longer exists'), findsOneWidget);
    expect(publisher.calls, ['token: removed transfer without an answer']);
    expect(changedCount, 0);
  });

  group('removing', () {
    testWidgets('names everything that is lost before it does', (tester) async {
      await openPage(
        tester,
        answering(transferDetailsJson(hasFee: true, notes: 'Rainy day'), onWrite: (_) => _removal),
      );
      await tapControl(tester, find.text('Remove transfer'));
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      for (final text in ['From: Checking', 'To: Savings', 'Fee: Checking', 'Rainy day', '-€1.50']) {
        expect(find.descendant(of: dialog, matching: find.text(text)), findsOneWidget, reason: text);
      }

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(writes(), isEmpty);
    });

    testWidgets('publishes with the token it has and closes the page', (tester) async {
      await openPage(tester, answering(transferDetailsJson(), onWrite: (_) => _removal));
      final requestedBefore = auth.tokenRequests;
      await remove(tester);

      expect(writes(), ['DELETE /api/v1/transfers/transfer']);
      expect(publisher.calls, ['token: removed transfer']);
      expect(auth.tokenRequests, requestedBefore + 1);
      expect(recalculations.followed, [<String>{}], reason: 'no balance changes');
      expect(find.text('Transfer removed'), findsOneWidget);
      expect(changedCount, 1);
    });

    testWidgets('follows the balance of an account whose fee goes', (tester) async {
      await openPage(
        tester,
        answering(transferDetailsJson(hasFee: true), onWrite: (_) => _removal),
      );
      await remove(tester);

      expect(recalculations.followed, [
        {'Checking'},
      ]);
    });

    testWidgets('and editing wait for unsaved edits on the page', (tester) async {
      hasUnsavedEdits = true;
      await openPage(tester, answering(transferDetailsJson()));
      for (final action in ['Remove transfer', 'Edit']) {
        await tapControl(tester, find.text(action));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Edit transfer'), findsNothing);
      }
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('is published when the user left meanwhile', (tester) async {
      final answer = Completer<http.Response>();
      await openPage(tester, answering(transferDetailsJson(), onWrite: (_) => answer.future));
      await tapControl(tester, find.text('Remove transfer'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Remove transfer'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pageBack();
      await tester.pumpAndSettle();
      answer.complete(_removal);
      await tester.pumpAndSettle();

      expect(publisher.calls, ['token: removed transfer']);
      expect(changedCount, 0);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('finds out that it worked when the answer got lost', (tester) async {
      var isRemoved = false;
      await openPage(tester, (request) {
        if (request.method == 'GET') return isRemoved ? _gone : _json(transferDetailsJson());
        isRemoved = true;
        throw http.ClientException('lost');
      });
      await remove(tester);

      expect(publisher.calls, ['token: removed transfer without an answer']);
      expect(find.text('Transfer removed'), findsOneWidget);
      expect(changedCount, 1);
    });

    testWidgets('finds out that it did not work', (tester) async {
      await openPage(
        tester,
        answering(transferDetailsJson(), onWrite: (_) => http.Response('', 502)),
      );
      await remove(tester);

      expect(find.text('Could not remove the transfer'), findsOneWidget);
      expect(find.text('From: Checking'), findsOneWidget);
      expect(publisher.calls, isEmpty);
    });

    testWidgets('admits when it cannot find out', (tester) async {
      var isLost = false;
      await openPage(tester, (request) {
        if (request.method == 'GET' && !isLost) return _json(transferDetailsJson());
        isLost = true;
        throw http.ClientException('lost');
      });
      await remove(tester);

      expect(find.textContaining('may be removed already'), findsOneWidget);
      expect(find.text('Remove transfer'), findsNothing);
      expect(publisher.calls, ['token: unanswered']);
    });

    testWidgets('is refused offline without asking', (tester) async {
      await openPage(tester, answering(transferDetailsJson()));
      connectivity.isOnline = false;
      await tapControl(tester, find.text('Remove transfer'));
      await tester.pumpAndSettle();

      expect(find.text('No connection to the server'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('editing', () {
    Future<void> openSheet(WidgetTester tester) async {
      await tapControl(tester, find.text('Edit'));
      await tester.pumpAndSettle();
    }

    Future<void> pickHousing(WidgetTester tester) async {
      await tester.tap(find.text('Uncategorized').last);
      await tester.pumpAndSettle();
      await tapControl(tester, find.text('Housing'));
      await tester.pumpAndSettle();
    }

    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    testWidgets('new notes show at once and keep the page', (tester) async {
      await openPage(
        tester,
        answering(
          transferDetailsJson(notes: 'Old'),
          onWrite: (_) => _json(transferDetailsJson(notes: 'New')),
        ),
      );
      await openSheet(tester);
      expect(find.text('Category'), findsNothing);
      await tester.enterText(find.byType(TextField), 'New');
      await save(tester);

      expect(jsonDecode(requests.last.body), {
        'transfer': {'notes': 'New'},
      });
      expect(find.text('New'), findsOneWidget);
      expect(find.text('Old'), findsNothing);
      expect(publisher.calls, ['token: published transfer']);
      expect(changedCount, 0);
    });

    testWidgets('a new category closes the page that shows the old one', (tester) async {
      await openPage(
        tester,
        answering(
          transferDetailsJson(takesCategory: true),
          onWrite: (_) => _json(transferDetailsJson(takesCategory: true)),
        ),
      );
      await openSheet(tester);
      CategoryAvatar tile() => tester.widget(find.byType(CategoryAvatar));
      expect(tile().category, isNull);
      await pickHousing(tester);
      expect(tile().category?.name, 'Housing');
      await save(tester);

      expect(jsonDecode(requests.last.body), {
        'transfer': {'category_id': 'housing'},
      });
      expect(changedCount, 1);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('a category that is not loaded is not shown as uncategorized', (tester) async {
      await openPage(
        tester,
        answering(
          transferDetailsJson(takesCategory: true, category: {'id': 'travel', 'name': 'Travel'}),
        ),
      );
      await openSheet(tester);

      final sheet = find.byType(BottomSheet);
      expect(find.descendant(of: sheet, matching: find.text('Travel')), findsOneWidget);
      expect(find.byType(CategoryAvatar), findsNothing);
    });

    testWidgets('a new category keeps the page of the other side', (tester) async {
      await openPage(
        tester,
        answering(
          transferDetailsJson(takesCategory: true),
          onWrite: (_) => _json(
            transferDetailsJson(takesCategory: true, category: {'id': 'housing', 'name': 'Housing'}),
          ),
        ),
        transactionId: 'transfer-in',
      );
      await openSheet(tester);
      await pickHousing(tester);
      await save(tester);

      expect(changedCount, 0);
      expect(find.text('Housing'), findsOneWidget);
    });

    testWidgets('new tags close the page of either side', (tester) async {
      await openPage(
        tester,
        answering(transferDetailsJson(), onWrite: (_) => _json(transferDetailsJson())),
        transactionId: 'transfer-in',
      );
      await openSheet(tester);
      await tapControl(tester, find.text('Tags'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trip'));
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      await save(tester);

      expect(jsonDecode(requests.last.body), {
        'transfer': {
          'tag_ids': ['trip'],
        },
      });
      expect(changedCount, 1);
    });

    testWidgets('someone who may only tag is offered nothing else', (tester) async {
      await openPage(
        tester,
        answering(transferDetailsJson(takesCategory: true, isContribution: true, canUpdate: false)),
      );
      await openSheet(tester);

      expect(find.text('Tags'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(SwitchListTile), findsNothing);
    });

    testWidgets('switches the investment contribution', (tester) async {
      await openPage(
        tester,
        answering(
          transferDetailsJson(isContribution: true),
          onWrite: (_) => _json(transferDetailsJson(isContribution: false)),
        ),
      );
      await openSheet(tester);
      await tester.tap(find.text('Investment contribution'));
      await tester.pump();
      await save(tester);

      expect(jsonDecode(requests.last.body), {
        'transfer': {'investment_contribution': false},
      });
      expect(changedCount, 1);
    });

    testWidgets('the sheet stays open while it saves', (tester) async {
      final answer = Completer<http.Response>();
      await openPage(tester, answering(transferDetailsJson(), onWrite: (_) => answer.future));
      await openSheet(tester);
      await tester.enterText(find.byType(TextField), 'Typed');
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.fling(find.text('Edit transfer'), const Offset(0, 900), 3000);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Edit transfer'), findsOneWidget);

      answer.complete(_json({'error': 'validation_failed', 'message': 'Not like this'}, 422));
      await tester.pumpAndSettle();
      expect(find.text('Not like this'), findsOneWidget);
      expect(find.text('Typed'), findsOneWidget);
    });

    testWidgets('leaving asks only when something was edited', (tester) async {
      await openPage(tester, answering(transferDetailsJson(notes: 'Old')));
      final sheet = find.text('Edit transfer');
      await openSheet(tester);
      await expectNoQuestionBeforeLeaving(tester, sheet, leave: tapBesideSheet);

      await openSheet(tester);
      await tester.enterText(find.byType(TextField), 'New');
      await tester.pump();
      await expectQuestionBeforeLeaving(tester, sheet, leave: tapBesideSheet);
      expect(writes(), isEmpty);
    });

    testWidgets('sends nothing when nothing changed', (tester) async {
      await openPage(tester, answering(transferDetailsJson(notes: 'Old')));
      await openSheet(tester);
      await save(tester);

      expect(writes(), isEmpty);
      expect(find.text('Edit transfer'), findsNothing);
    });

    testWidgets('a failure keeps what was typed', (tester) async {
      await openPage(
        tester,
        answering(transferDetailsJson(), onWrite: (_) => throw http.ClientException('lost')),
      );
      await openSheet(tester);
      await tester.enterText(find.byType(TextField), 'Typed');
      await save(tester);

      expect(find.textContaining('You can safely save again'), findsOneWidget);
      expect(find.text('Typed'), findsOneWidget);
      expect(publisher.calls, ['token: unanswered']);
    });
  });
}
