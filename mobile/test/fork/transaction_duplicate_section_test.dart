import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/pending_duplicate_publisher.dart';
import 'package:sure_mobile/fork/pending_duplicate_service.dart';
import 'package:sure_mobile/fork/transaction_duplicate_section.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_button.dart';

import '../support/taps.dart';

class _FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  int tokenRequests = 0;

  @override
  Future<String?> getValidAccessToken() async {
    tokenRequests++;
    return 'token';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingPublisher implements PendingDuplicatePublisher {
  final calls = <String>[];

  @override
  Future<void> publishRemoval({
    required String accessToken,
    required String removedId,
    Transaction? booked,
  }) async =>
      calls.add('removed $removedId for ${booked?.id}');

  @override
  Future<void> showCached({required String accessToken}) async => calls.add('show cached');

  @override
  void syncInBackground({required String accessToken}) => calls.add('sync');
}

Map<String, dynamic> _booked(
  String id, {
  String name = 'RESTAURANT GMBH',
  int amountCents = 4600,
  String currency = 'EUR',
}) =>
    {
      'id': id,
      'name': name,
      'date': '2026-11-15',
      'amount_cents': amountCents,
      'currency': currency,
    };

http.Response _answer({
  int pendingCents = 4000,
  bool inTransfer = false,
  Map<String, dynamic>? suggestion,
  List<Map<String, dynamic>> candidates = const [],
  bool canMerge = true,
  bool canDismiss = true,
  int totalPages = 1,
}) =>
    http.Response(
      jsonEncode({
        'transaction': {
          'id': 'hold',
          'name': 'Restaurant hold',
          'date': '2026-11-12',
          'amount_cents': pendingCents,
          'currency': suggestion?['currency'] ?? 'EUR',
        },
        'in_transfer': inTransfer,
        'can_merge': canMerge,
        'can_dismiss': canDismiss,
        'suggestion': suggestion,
        'candidates': candidates,
        'pagination': {'total_pages': totalPages},
      }),
      200,
    );

http.Response _error(int status, String code, [String message = 'Server says no']) =>
    http.Response(jsonEncode({'error': code, 'message': message}), status);

final _gone = _error(404, 'not_found');

typedef _Respond = FutureOr<http.Response> Function(http.Request request);

void main() {
  late String transactionId;
  late List<http.Request> requests;
  late _RecordingPublisher publisher;
  late _FakeAuthProvider auth;
  late bool hasUnsavedEdits;
  var idCount = 0;

  // The store remembers resolved hints, so every test needs an id of its own
  setUp(() {
    transactionId = 'hold-${idCount++}';
    hasUnsavedEdits = false;
  });

  List<String> methods() => [for (final request in requests) request.method];

  Future<void> openPage(
    WidgetTester tester, {
    required _Respond respond,
    bool pending = true,
    bool possibleDuplicate = false,
    bool hideAmounts = false,
    bool settles = true,
  }) async {
    TransactionMetaStore.instance.record({
      'id': transactionId,
      'pending': pending,
      'possible_duplicate': possibleDuplicate,
    });
    requests = [];
    publisher = _RecordingPublisher();
    auth = _FakeAuthProvider();
    final service = PendingDuplicateService(
      client: MockClient((request) async {
        requests.add(request);
        return respond(request);
      }),
    );
    final transaction = OfflineTransaction(
      id: transactionId,
      localId: 'local',
      accountId: 'checking',
      name: 'Restaurant hold',
      date: '2026-11-12',
      amount: '€40.00',
      currency: 'EUR',
      nature: 'expense',
      syncStatus: SyncStatus.synced,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hideAmounts)),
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
                    builder: (context) => Scaffold(
                      appBar: AppBar(title: const Text('Detail')),
                      body: SingleChildScrollView(
                        child: TransactionDuplicateSection(
                          transaction: transaction,
                          service: service,
                          publisher: publisher,
                          onRemoved: () => Navigator.of(context).pop(),
                          hasUnsavedEdits: () => hasUnsavedEdits,
                        ),
                      ),
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    if (settles) {
      await tester.pumpAndSettle();
      return;
    }
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tapControl(tester, find.text(label));
    await tester.pumpAndSettle();
  }

  Finder inDialog(Finder matching) =>
      find.descendant(of: find.byType(AlertDialog), matching: matching);

  Future<void> confirmMerge(WidgetTester tester) async {
    await tester.tap(inDialog(find.text('Merge')));
    await tester.pumpAndSettle();
  }

  _Respond suggesting(http.Response Function(http.Request request) answerWrite) =>
      (request) => request.method == 'GET'
          ? _answer(suggestion: _booked('booked'))
          : answerWrite(request);

  group('without a suggestion', () {
    testWidgets('a booked transaction shows nothing', (tester) async {
      await openPage(tester, pending: false, respond: (_) => _answer());

      expect(find.text('Find the booking'), findsNothing);
      expect(requests, isEmpty);
    });

    testWidgets('a pending one offers to find the booking, without a request', (tester) async {
      await openPage(tester, respond: (_) => _answer());

      expect(find.text('Already booked?'), findsOneWidget);
      expect(find.text('Merge'), findsNothing);
      expect(requests, isEmpty);
    });
  });

  group('the suggestion', () {
    testWidgets('shows name, date and amount of the booking', (tester) async {
      await openPage(tester, possibleDuplicate: true, respond: suggesting((_) => _gone));

      expect(find.text('RESTAURANT GMBH'), findsOneWidget);
      expect(find.text('Nov 15, 2026'), findsOneWidget);
      expect(find.text('-€46.00'), findsOneWidget);
      expect(find.text('Merge'), findsOneWidget);
      expect(find.text('Not the same'), findsOneWidget);
      expect(find.text('Find the booking'), findsOneWidget);
    });

    testWidgets('hides the amount in privacy mode, also in the confirmation', (tester) async {
      await openPage(
        tester,
        possibleDuplicate: true,
        hideAmounts: true,
        respond: suggesting((_) => _gone),
      );
      expect(find.text('-€••••'), findsOneWidget);

      await tap(tester, 'Merge');
      expect(inDialog(find.text('-€••••')), findsNWidgets(2));
      expect(find.textContaining('46'), findsNothing);
      expect(find.textContaining('40'), findsNothing);
    });

    for (final (currency, cents, shown) in [
      ('HUF', 1500, '1,500'),
      ('JPY', 1500, '1,500'),
      ('KWD', 1500000, '1,500.000'),
    ]) {
      testWidgets('scales $currency as the server does', (tester) async {
        await openPage(
          tester,
          possibleDuplicate: true,
          respond: (_) => _answer(
            suggestion: _booked('booked', amountCents: cents, currency: currency),
          ),
        );

        final amount = RegExp('^-\\D*${RegExp.escape(shown)}\$');
        expect(find.textContaining(amount), findsOneWidget);
      });
    }

    testWidgets('offers only what the user may do', (tester) async {
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: (_) => _answer(
          suggestion: _booked('booked'),
          canMerge: false,
          canDismiss: false,
        ),
      );

      expect(find.text('Merge'), findsNothing);
      expect(find.text('Not the same'), findsNothing);
      expect(find.text("You can't merge transactions in this account"), findsOneWidget);
    });

    testWidgets('finding the booking waits for it', (tester) async {
      final answer = Completer<http.Response>();
      await openPage(tester, possibleDuplicate: true, settles: false, respond: (_) => answer.future);
      VoidCallback? findAction() => tester
          .widget<SureButton>(find.widgetWithText(SureButton, 'Find the booking'))
          .onPressed;
      expect(findAction(), isNull);

      answer.complete(_answer(suggestion: _booked('booked')));
      await tester.pumpAndSettle();
      expect(findAction(), isNotNull);
    });

    testWidgets('can be loaded again after a failure', (tester) async {
      var isOnline = false;
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: (_) =>
            isOnline ? _answer(suggestion: _booked('booked')) : throw http.ClientException('offline'),
      );
      expect(find.text('No connection to the server'), findsOneWidget);
      expect(find.text('Merge'), findsNothing);

      isOnline = true;
      await tap(tester, 'Try again');

      expect(find.text('RESTAURANT GMBH'), findsOneWidget);
      expect(find.text('No connection to the server'), findsNothing);
    });

    testWidgets('drops the hint when the server knows of no suggestion', (tester) async {
      await openPage(tester, possibleDuplicate: true, respond: (_) => _answer());

      expect(find.text('Possible duplicate detected'), findsNothing);
      expect(find.text('Already booked?'), findsOneWidget);
      expect(TransactionMetaStore.instance.get(transactionId).possibleDuplicate, isFalse);
    });

    testWidgets('closes the page of a transaction that is gone', (tester) async {
      await openPage(tester, possibleDuplicate: true, respond: (_) => _gone);

      expect(find.text('Detail'), findsNothing);
      expect(find.text('This pending transaction no longer exists'), findsOneWidget);
      expect(publisher.calls, ['removed $transactionId for null']);
    });
  });

  group('merging', () {
    testWidgets('says what stays and what goes, then closes the page', (tester) async {
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: suggesting((_) => http.Response(jsonEncode({'id': 'booked'}), 200)),
      );
      await tap(tester, 'Merge');

      double topOf(String text) => tester.getTopLeft(inDialog(find.text(text))).dy;
      final order = [
        'Stays',
        'RESTAURANT GMBH',
        'Is deleted',
        'Restaurant hold',
      ].map(topOf).toList();
      expect(order, [...order]..sort());
      expect(inDialog(find.text('-€46.00')), findsOneWidget);
      expect(inDialog(find.text('-€40.00')), findsOneWidget);
      expect(inDialog(find.byIcon(Icons.warning_amber)), findsNothing);
      expect(methods(), ['GET']);

      auth.tokenRequests = 0;
      await confirmMerge(tester);

      expect(methods(), ['GET', 'POST']);
      expect(jsonDecode(requests.last.body), {
        'pending_duplicate': {'posted_transaction_id': 'booked'},
      });
      expect(auth.tokenRequests, 1);
      expect(publisher.calls, ['removed $transactionId for booked']);
      expect(find.text('Merged with the booking'), findsOneWidget);
      expect(find.text('Detail'), findsNothing);
    });

    for (final (pendingCents, bookedCents, warning) in [
      (4000, 5200, null),
      (4000, 5201, 'The two amounts differ clearly'),
      (4000, 2799, 'The two amounts differ clearly'),
      (0, 100, 'The two amounts differ clearly'),
      (-4000, -4000, null),
      (4000, -4000, 'One of the two is income'),
      (-4000, 4000, 'One of the two is income'),
    ]) {
      testWidgets('a hold of $pendingCents booked as $bookedCents warns: $warning',
          (tester) async {
        await openPage(
          tester,
          possibleDuplicate: true,
          respond: (_) => _answer(
            pendingCents: pendingCents,
            suggestion: _booked('booked', amountCents: bookedCents),
          ),
        );
        await tap(tester, 'Merge');

        final icons = inDialog(find.byIcon(Icons.warning_amber));
        expect(icons, warning == null ? findsNothing : findsOneWidget);
        if (warning != null) expect(inDialog(find.textContaining(warning)), findsOneWidget);
      });
    }

    testWidgets('says that the transfer of the hold is deleted', (tester) async {
      await openPage(
        tester,
        respond: (_) => _answer(
          inTransfer: true,
          candidates: [_booked('first', name: 'Zoo', amountCents: 4000)],
        ),
      );
      await tap(tester, 'Find the booking');
      await tap(tester, 'Zoo');

      expect(inDialog(find.textContaining('Merging deletes this transfer')), findsOneWidget);
    });

    testWidgets('waits until edits on the page are saved or undone', (tester) async {
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: (_) => _answer(suggestion: _booked('booked')),
      );
      hasUnsavedEdits = true;
      for (final action in ['Merge', 'Find the booking']) {
        await tap(tester, action);
        expect(find.textContaining('You have unsaved changes'), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Which transaction is the booking?'), findsNothing);
        ScaffoldMessenger.of(tester.element(find.text('Detail'))).clearSnackBars();
        await tester.pumpAndSettle();
      }

      hasUnsavedEdits = false;
      await tap(tester, 'Merge');
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('sends nothing when cancelled', (tester) async {
      await openPage(tester, possibleDuplicate: true, respond: suggesting((_) => _gone));
      await tap(tester, 'Merge');
      await tap(tester, 'Cancel');

      expect(methods(), ['GET']);
      expect(find.text('Detail'), findsOneWidget);
    });

    testWidgets('a refusal says why, reloads and keeps the page', (tester) async {
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: suggesting((_) => _error(422, 'merge_failed', 'Could not merge transactions')),
      );
      await tap(tester, 'Merge');
      await confirmMerge(tester);

      expect(find.text('Could not merge transactions'), findsOneWidget);
      expect(methods(), ['GET', 'POST', 'GET']);
      expect(publisher.calls, ['sync']);
      expect(find.text('Detail'), findsOneWidget);
    });

    testWidgets('a lost answer counts as merged when the transaction is gone', (tester) async {
      var isMerged = false;
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: (request) {
          if (request.method == 'POST') {
            isMerged = true;
            throw http.ClientException('lost');
          }
          return isMerged ? _gone : _answer(suggestion: _booked('booked'));
        },
      );
      await tap(tester, 'Merge');
      await confirmMerge(tester);

      expect(methods(), ['GET', 'POST', 'GET']);
      expect(publisher.calls, ['removed $transactionId for null']);
      expect(find.text('Merged with the booking'), findsOneWidget);
      expect(find.text('Detail'), findsNothing);
    });

    testWidgets('a request that never arrived can be repeated', (tester) async {
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: suggesting((_) => throw http.ClientException('lost')),
      );
      await tap(tester, 'Merge');
      await confirmMerge(tester);

      expect(find.text('Could not merge the transactions'), findsOneWidget);
      expect(find.text('Merge'), findsOneWidget);
      expect(publisher.calls, isEmpty);
    });

    testWidgets('while the outcome is unknown, only checking again is offered', (tester) async {
      var isOnline = true;
      var isMerged = false;
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: (request) {
          if (request.method == 'POST') {
            isOnline = false;
            isMerged = true;
          }
          if (!isOnline) throw http.ClientException('offline');
          return isMerged ? _gone : _answer(suggestion: _booked('booked'));
        },
      );
      await tap(tester, 'Merge');
      await confirmMerge(tester);

      expect(find.textContaining('may be merged already'), findsOneWidget);
      expect(find.text('Merge'), findsNothing);
      expect(find.text('Find the booking'), findsNothing);

      isOnline = true;
      await tap(tester, 'Try again');

      expect(find.text('Merged with the booking'), findsOneWidget);
      expect(find.text('Detail'), findsNothing);
    });

    testWidgets('leaving meanwhile still publishes, and closes nothing else', (tester) async {
      final answer = Completer<http.Response>();
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: (request) {
          if (request.method == 'POST') return answer.future;
          return _answer(suggestion: _booked('booked'));
        },
      );
      await tap(tester, 'Merge');
      await tester.tap(inDialog(find.text('Merge')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // The page is still mounted while it closes
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Detail'), findsOneWidget);
      answer.complete(http.Response(jsonEncode({'id': 'booked'}), 200));
      await tester.pumpAndSettle();

      expect(publisher.calls, ['removed $transactionId for booked']);
      expect(find.text('Merged with the booking'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('leaving before an unknown outcome still tells about it', (tester) async {
      final answer = Completer<http.Response>();
      var isOnline = true;
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: (request) {
          if (request.method == 'POST') return answer.future;
          if (!isOnline) throw http.ClientException('offline');
          return _answer(suggestion: _booked('booked'));
        },
      );
      await tap(tester, 'Merge');
      await tester.tap(inDialog(find.text('Merge')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Detail'), findsNothing);

      isOnline = false;
      answer.completeError(http.ClientException('lost'));
      await tester.pumpAndSettle();

      expect(find.textContaining('may be merged already'), findsOneWidget);
      expect(publisher.calls, isEmpty);
    });

    testWidgets('closes what was opened over the page meanwhile', (tester) async {
      final answer = Completer<http.Response>();
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: (request) {
          if (request.method == 'POST') return answer.future;
          return _answer(suggestion: _booked('booked'));
        },
      );
      await tap(tester, 'Merge');
      await tester.tap(inDialog(find.text('Merge')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final detail = tester.element(find.text('Detail'));
      unawaited(showDialog<void>(context: detail, builder: (_) => const Text('Something else')));
      await tester.pump();
      expect(find.text('Something else'), findsOneWidget);
      answer.complete(http.Response(jsonEncode({'id': 'booked'}), 200));
      await tester.pumpAndSettle();

      expect(find.text('Something else'), findsNothing);
      expect(find.text('Detail'), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });
  });

  group('dismissing', () {
    testWidgets('keeps the page and the hint away, even from an older answer', (tester) async {
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: suggesting((_) => http.Response('{}', 200)),
      );
      await tap(tester, 'Not the same');

      expect(methods(), ['GET', 'DELETE']);
      expect(find.text('Kept as separate transactions'), findsOneWidget);
      expect(find.text('RESTAURANT GMBH'), findsNothing);
      expect(find.text('Find the booking'), findsOneWidget);
      expect(publisher.calls, ['show cached']);

      TransactionMetaStore.instance
          .record({'id': transactionId, 'pending': true, 'possible_duplicate': true});
      final meta = TransactionMetaStore.instance.get(transactionId);
      expect(meta.possibleDuplicate, isFalse);
      expect(meta.pending, isTrue);
    });

    testWidgets('its button shows it, not the one for merging', (tester) async {
      final answer = Completer<http.Response>();
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: (request) {
          if (request.method == 'DELETE') return answer.future;
          return _answer(suggestion: _booked('booked'));
        },
      );
      await tapControl(tester, find.text('Not the same'));
      await tester.pump();
      bool isLoading(String label) =>
          tester.widget<SureButton>(find.widgetWithText(SureButton, label)).loading;
      expect(isLoading('Not the same'), isTrue);
      expect(isLoading('Merge'), isFalse);

      answer.complete(http.Response('{}', 200));
      await tester.pumpAndSettle();
      expect(find.text('Kept as separate transactions'), findsOneWidget);
    });

    testWidgets('two taps before the button is disabled send one request', (tester) async {
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: suggesting((_) => http.Response('{}', 200)),
      );
      final button = tester.widget<SureButton>(find.widgetWithText(SureButton, 'Not the same'));
      button.onPressed?.call();
      button.onPressed?.call();
      await tester.pumpAndSettle();

      expect(methods(), ['GET', 'DELETE']);
    });

    testWidgets('a lost answer is looked up', (tester) async {
      var isDismissed = false;
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: (request) {
          if (request.method == 'DELETE') {
            isDismissed = true;
            throw http.ClientException('lost');
          }
          return _answer(suggestion: isDismissed ? null : _booked('booked'));
        },
      );
      await tap(tester, 'Not the same');

      expect(find.text('Kept as separate transactions'), findsOneWidget);
      expect(find.text('Not the same'), findsNothing);
    });

    testWidgets('a failure keeps the suggestion', (tester) async {
      await openPage(
        tester,
        possibleDuplicate: true,
        respond: suggesting((_) => _error(500, 'internal_server_error')),
      );
      await tap(tester, 'Not the same');

      expect(find.text('Could not dismiss the suggestion'), findsOneWidget);
      expect(find.text('Not the same'), findsOneWidget);
      expect(publisher.calls, isEmpty);
    });
  });

  group('finding the booking', () {
    testWidgets('lists every page in the order of the server and merges the pick', (tester) async {
      await openPage(tester, respond: (request) {
        if (request.method == 'POST') return http.Response(jsonEncode({'id': 'second'}), 200);
        final page = request.url.queryParameters['page'];
        final candidate = page == '1'
            ? _booked('first', name: 'Zoo')
            : _booked('second', name: 'Bakery');
        return _answer(candidates: [candidate], totalPages: 2);
      });
      await tap(tester, 'Find the booking');
      expect(find.text('Zoo'), findsOneWidget);
      expect(find.text('Bakery'), findsNothing);

      await tap(tester, 'Show more');
      expect(find.text('Show more'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Zoo')).dy,
        lessThan(tester.getTopLeft(find.text('Bakery')).dy),
      );

      await tap(tester, 'Bakery');
      await confirmMerge(tester);

      expect(jsonDecode(requests.last.body), {
        'pending_duplicate': {'posted_transaction_id': 'second'},
      });
      expect(publisher.calls, ['removed $transactionId for second']);
      expect(find.text('Detail'), findsNothing);
    });

    testWidgets('says when there is none', (tester) async {
      await openPage(tester, respond: (_) => _answer());
      await tap(tester, 'Find the booking');

      expect(find.text('No booked transactions found in this account'), findsOneWidget);
    });

    testWidgets('cannot pick with a read-only share', (tester) async {
      await openPage(
        tester,
        respond: (_) => _answer(candidates: [_booked('first', name: 'Zoo')], canMerge: false),
      );
      await tap(tester, 'Find the booking');
      expect(find.text("You can't merge transactions in this account"), findsOneWidget);

      await tap(tester, 'Zoo');
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('can be loaded again after a failure', (tester) async {
      var isOnline = false;
      await openPage(
        tester,
        respond: (_) => isOnline
            ? _answer(candidates: [_booked('first', name: 'Zoo')])
            : throw http.ClientException('offline'),
      );
      await tap(tester, 'Find the booking');
      expect(find.text('No connection to the server'), findsOneWidget);

      isOnline = true;
      await tap(tester, 'Try again');
      expect(find.text('Zoo'), findsOneWidget);
      expect(find.text('No connection to the server'), findsNothing);
    });

    testWidgets('names a server without the endpoint', (tester) async {
      await openPage(
        tester,
        respond: (_) => http.Response('{"status":404,"error":"Not Found"}', 404),
      );
      await tap(tester, 'Find the booking');

      expect(find.text("Your server can't do this yet. Update it first."), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(publisher.calls, isEmpty);
    });

    testWidgets('closes sheet and page when the transaction is gone', (tester) async {
      await openPage(tester, respond: (_) => _gone);
      await tap(tester, 'Find the booking');

      expect(find.text('Which transaction is the booking?'), findsNothing);
      expect(find.text('Detail'), findsNothing);
      expect(publisher.calls, ['removed $transactionId for null']);
    });
  });
}
