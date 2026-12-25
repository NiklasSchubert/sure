import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_cache.dart';
import 'package:sure_mobile/fork/quick_categorize_publisher.dart';
import 'package:sure_mobile/fork/quick_categorize_screen.dart';
import 'package:sure_mobile/fork/quick_categorize_service.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_card.dart';

import '../support/category_fakes.dart';
import '../support/feedback.dart';
import '../support/refused_connection.dart';
import '../support/taps.dart';

class _RecordingPublisher implements QuickCategorizePublisher {
  final List<(Set<String>, String?)> published = [];
  int unknownCount = 0;
  int closedCount = 0;

  @override
  void close() => closedCount++;

  @override
  Future<void> publish({
    required String accessToken,
    required Set<String> transactionIds,
    required models.Category? category,
  }) async =>
      published.add((transactionIds, category?.id));

  @override
  Future<void> publishUnknown({required String accessToken}) async => unknownCount++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// Groups by name like the server, largest first.
class _Server {
  Map<String, String> uncategorized = {
    'n1': 'Netflix',
    'n2': 'Netflix',
    'n3': 'Netflix',
    'b1': 'Bakery',
    'b2': 'Bakery',
    'k1': 'Kiosk',
  };
  Map<String, String> ruleTexts = {};
  Set<String> changedElsewhere = {};
  bool canCreateRules = true;
  bool ruleFails = false;
  bool ruleHadRun = false;
  int pageSize = 10;
  int shownPerGroup = 100;
  String currency = 'USD';

  final List<Map<String, dynamic>> categorizations = [];
  final List<int> offsets = [];
  final Map<String, Map<String, String>> _undoables = {};

  /// Answer instead when they return something, before or after the work.
  FutureOr<http.Response?> Function(http.Request)? before;
  FutureOr<http.Response?> Function(http.Request)? after;

  Map<String, dynamic> _group(String name, List<String> ids) => {
        'name': name,
        'grouping_key': ruleTexts[name] ?? name,
        'transaction_type': 'expense',
        'transactions_count': ids.length,
        'totals': [
          {'currency': currency, 'amount_cents': 1000 * ids.length},
        ],
        'transactions': [
          for (final id in ids.take(shownPerGroup))
            {
              'id': id,
              'name': '${uncategorized[id]} $id',
              'date': '2026-11-15',
              'amount_cents': 1000,
              'currency': currency,
              'account': {'id': 'checking', 'name': 'Checking'},
            },
        ],
      };

  http.Response _groups(http.Request request) {
    final offset = int.parse(request.url.queryParameters['offset']!);
    offsets.add(offset);
    final idsByName = <String, List<String>>{};
    uncategorized.forEach((id, name) => idsByName.putIfAbsent(name, () => []).add(id));
    final groups = idsByName.entries.toList()
      ..sort((a, b) {
        final bySize = b.value.length.compareTo(a.value.length);
        return bySize != 0 ? bySize : a.key.compareTo(b.key);
      });
    final rest = groups.skip(offset);
    return _json({
      'uncategorized_count': uncategorized.length,
      'recent_category_ids': ['fun'],
      'can_create_rules': canCreateRules,
      'has_more': rest.length > pageSize,
      'groups': [for (final group in rest.take(pageSize)) _group(group.key, group.value)],
    });
  }

  http.Response _matches(http.Request request) {
    final text = request.url.queryParameters['grouping_key']!;
    final ids = uncategorized.keys
        .where((id) => uncategorized[id]!.toLowerCase().contains(text.toLowerCase()))
        .toList();
    return _json(_group(text, ids));
  }

  http.Response _categorize(http.Request request) {
    final body = (jsonDecode(request.body) as Map)['categorization'] as Map<String, dynamic>;
    categorizations.add(body);
    final asked = (body['transaction_ids'] as List).cast<String>();
    final done = asked.where((id) => !changedElsewhere.contains(id)).toList();
    final token = 'undo-${categorizations.length}';
    _undoables[token] = {for (final id in done) id: uncategorized[id]!};
    uncategorized = {
      for (final MapEntry(:key, :value) in uncategorized.entries)
        if (!asked.contains(key)) key: value,
    };
    final asksForRule = body['create_rule'] == true;
    return _json({
      'categorized_transaction_ids': done,
      'skipped_transaction_ids': asked.where(changedElsewhere.contains).toList(),
      'uncategorized_count': uncategorized.length,
      'rule': asksForRule && !ruleFails ? {'id': 'r', 'name': body['grouping_key']} : null,
      'rule_failed': asksForRule && ruleFails,
      'undo_token': done.isEmpty ? null : token,
    });
  }

  http.Response _undo(http.Request request) {
    final restored = _undoables.remove((jsonDecode(request.body) as Map)['undo_token']) ?? {};
    uncategorized = {...uncategorized, ...restored};
    return _json({
      'restored_transaction_ids': restored.keys.toList(),
      'skipped_transaction_ids': <String>[],
      'rule_kept': false,
      'rule_had_run': ruleHadRun,
      'uncategorized_count': uncategorized.length,
    });
  }

  late final client = MockClient((request) async {
    final early = await before?.call(request);
    if (early != null) return early;

    final http.Response answer;
    if (request.url.path.endsWith('/matches')) {
      answer = _matches(request);
    } else if (request.url.path.endsWith('/undo')) {
      answer = _undo(request);
    } else {
      answer = request.method == 'GET' ? _groups(request) : _categorize(request);
    }
    return await after?.call(request) ?? answer;
  });
}

void main() {
  late Object refused;
  setUpAll(() async => refused = await refusedConnection());

  late _Server server;
  late _RecordingPublisher publisher;
  late CategoryCache categoryCache;
  late PrivacyProvider privacy;
  String? token;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    publisher = _RecordingPublisher();
    token = 'token';
    privacy = PrivacyProvider(initialHidden: false);
    categoryCache = CategoryCache();
    await categoryCache.replace([
      models.Category(id: 'fun', name: 'Fun'),
      models.Category(id: 'food', name: 'Food'),
    ]);
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<CategoriesProvider>.value(value: FakeCategoriesProvider([])),
          ChangeNotifierProvider.value(value: privacy),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => QuickCategorizeScreen(
                    service: QuickCategorizeService(client: server.client),
                    publisher: publisher,
                    categoryCache: categoryCache,
                    accessTokenLoader: () async => token,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tapControl(tester, find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> assignFun(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(ActionChip, 'Fun'));
    await tester.pumpAndSettle();
  }

  bool createsRule(WidgetTester tester) =>
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

  double? progress(WidgetTester tester) =>
      tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value;

  Finder groupTitle(String name) => find.text(name);

  testWidgets('walks through the groups to a friendly end', (tester) async {
    await pumpScreen(tester);
    expect(groupTitle('Netflix'), findsOneWidget);
    expect(find.text(r'Expense · 3 transactions · $30.00'), findsOneWidget);
    expect(find.text('6 uncategorized transactions remaining'), findsOneWidget);

    await assignFun(tester);
    expect(server.categorizations.single['category_id'], 'fun');
    expect(server.categorizations.single['transaction_ids'], ['n1', 'n2', 'n3']);
    expect(find.text('3 transactions categorized as Fun'), findsOneWidget);
    expect(groupTitle('Bakery'), findsOneWidget);
    expect(find.text('3 uncategorized transactions remaining'), findsOneWidget);

    await assignFun(tester);
    expect(groupTitle('Kiosk'), findsOneWidget);
    await assignFun(tester);

    expect(find.text('All transactions are categorized'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(find.text('Skip'), findsNothing);
    expect(publisher.published.map((change) => change.$1), [
      {'n1', 'n2', 'n3'},
      {'b1', 'b2'},
      {'k1'},
    ]);
    expect(publisher.published.map((change) => change.$2), ['fun', 'fun', 'fun']);
  });

  testWidgets('offers every category in the picker, but not "Uncategorized"', (tester) async {
    await pumpScreen(tester);
    await tapText(tester, 'Choose category');
    expect(find.text('Uncategorized'), findsNothing);
    await tapText(tester, 'Food');

    expect(server.categorizations.single['category_id'], 'food');
    expect(find.text('3 transactions categorized as Food'), findsOneWidget);
  });

  testWidgets('leaves out what is not selected and stays with the group', (tester) async {
    await pumpScreen(tester);
    expect(createsRule(tester), isTrue);

    await tapText(tester, 'Netflix n2');
    expect(createsRule(tester), isFalse);
    expect(find.text('2 of 3 selected'), findsOneWidget);
    await assignFun(tester);

    expect(server.categorizations.single['transaction_ids'], ['n1', 'n3']);
    expect(server.categorizations.single.containsKey('create_rule'), isFalse);
    expect(groupTitle('Netflix'), findsOneWidget);
    expect(find.text(r'Expense · 1 transaction · $10.00'), findsOneWidget);
    expect(find.text('1 of 1 selected'), findsOneWidget);
  });

  testWidgets('cannot assign a category to nothing', (tester) async {
    await pumpScreen(tester);
    await tapText(tester, 'Select none');
    await assignFun(tester);
    expect(server.categorizations, isEmpty);

    await tapText(tester, 'Select all');
    await assignFun(tester);
    expect(server.categorizations, hasLength(1));
  });

  testWidgets('sends one request for a double tap', (tester) async {
    final answer = Completer<http.Response?>();
    await pumpScreen(tester);
    server.before = (_) => answer.future;

    final chip = tester.widget<ActionChip>(find.widgetWithText(ActionChip, 'Fun'));
    chip.onPressed!();
    chip.onPressed!();
    server.before = null;
    answer.complete(null);
    await tester.pumpAndSettle();

    expect(server.categorizations, hasLength(1));
  });

  testWidgets('hides amounts in privacy mode', (tester) async {
    privacy = PrivacyProvider(initialHidden: true);
    await pumpScreen(tester);

    expect(find.textContaining(r'$30'), findsNothing);
    expect(find.textContaining(r'$10'), findsNothing);
    expect(find.textContaining('••••'), findsWidgets);
  });

  for (final (currency, amount) in [('HUF', '3,000'), ('JPY', '3,000'), ('KWD', '3.000')]) {
    testWidgets('scales $currency by its own minor units', (tester) async {
      server.currency = currency;
      await pumpScreen(tester);
      expect(find.textContaining(RegExp('3 transactions · \\D*${RegExp.escape(amount)}\$')), findsOneWidget);
    });
  }

  group('skipping', () {
    testWidgets('goes on and can show the groups again', (tester) async {
      await pumpScreen(tester);
      await tapText(tester, 'Skip');
      expect(groupTitle('Bakery'), findsOneWidget);
      await assignFun(tester);
      await tapText(tester, 'Skip');

      expect(find.text("That's all for now"), findsOneWidget);
      expect(find.text('4 uncategorized transactions remaining'), findsOneWidget);
      expect(server.categorizations, hasLength(1));

      await tapText(tester, 'Show skipped ones again');
      expect(groupTitle('Netflix'), findsOneWidget);
    });

    testWidgets('loads the groups behind the skipped ones', (tester) async {
      server.pageSize = 1;
      await pumpScreen(tester);
      await tapText(tester, 'Skip');
      expect(groupTitle('Bakery'), findsOneWidget);
      await assignFun(tester);

      expect(groupTitle('Kiosk'), findsOneWidget);
      expect(server.offsets, [0, 0, 1, 0, 1]);
    });

    testWidgets('does not hide a larger group that an undo brought back', (tester) async {
      await pumpScreen(tester);
      await assignFun(tester);
      await tapText(tester, 'Skip');
      await tapText(tester, 'Undo');

      expect(groupTitle('Netflix'), findsOneWidget);
      await tapText(tester, 'Skip');
      expect(groupTitle('Kiosk'), findsOneWidget);
    });

    testWidgets('the rest of a group does not hide one never seen', (tester) async {
      server
        ..uncategorized = {'n1': 'Netflix', 'n2': 'Netflix', 'n3': 'Netflix', 'b1': 'Bakery', 'b2': 'Bakery'}
        ..pageSize = 1;
      await pumpScreen(tester);
      await tapText(tester, 'Netflix n3');
      await assignFun(tester);
      await tapText(tester, 'Skip');

      expect(groupTitle('Bakery'), findsOneWidget);
    });
  });

  testWidgets('shows the rest of a very large group next', (tester) async {
    server.shownPerGroup = 2;
    await pumpScreen(tester);
    expect(find.textContaining('These are the newest 2'), findsOneWidget);

    await assignFun(tester);
    expect(server.offsets, [0, 0]);
    await tapText(tester, 'Skip');
    await tapText(tester, 'Skip');
    expect(find.text('Netflix n3'), findsOneWidget);
  });

  testWidgets('creates one rule for all parts of a very large group', (tester) async {
    server
      ..uncategorized = {for (var i = 1; i <= 5; i++) 'n$i': 'Netflix'}
      ..shownPerGroup = 2;
    await pumpScreen(tester);
    expect(createsRule(tester), isTrue);
    await assignFun(tester);
    expect(createsRule(tester), isFalse);
    final note = find.textContaining('already asked for this rule');
    final card = find.ancestor(of: note, matching: find.byType(SureCard));
    expect(tester.getRect(card).bottom - tester.getRect(note).bottom, greaterThanOrEqualTo(12));

    // Undoing the first part deletes its rule, so it is offered again
    await tapText(tester, 'Undo');
    expect(createsRule(tester), isTrue);
    await assignFun(tester);
    await assignFun(tester);
    await assignFun(tester);

    expect(
      server.categorizations.map((body) => body['create_rule'] == true),
      [true, true, false, false],
    );
  });

  group('the rule', () {
    testWidgets('is explained, and created with what the web would use', (tester) async {
      await pumpScreen(tester);
      expect(find.textContaining('expenses whose name contains "Netflix"'), findsOneWidget);
      await assignFun(tester);

      expect(server.categorizations.single['create_rule'], isTrue);
      expect(server.categorizations.single['grouping_key'], 'Netflix');
      expect(server.categorizations.single['transaction_type'], 'expense');
      expect(find.text('Rule "Netflix" created'), findsOneWidget);
    });

    testWidgets('is off for a single transaction', (tester) async {
      server.uncategorized = {'k1': 'Kiosk'};
      await pumpScreen(tester);
      expect(createsRule(tester), isFalse);
    });

    testWidgets('is off, with a warning, when it would not find the group', (tester) async {
      server.ruleTexts = {'Netflix': 'Netflix Inc.'};
      await pumpScreen(tester);
      expect(createsRule(tester), isFalse);
      expect(find.textContaining('would not find them'), findsNothing);

      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(find.textContaining('would not find them'), findsOneWidget);
    });

    testWidgets('is not offered to guests', (tester) async {
      server.canCreateRules = false;
      await pumpScreen(tester);
      expect(find.byType(SwitchListTile), findsNothing);
      await assignFun(tester);
      expect(server.categorizations.single.containsKey('create_rule'), isFalse);
    });

    testWidgets('says when only the rule failed', (tester) async {
      server.ruleFails = true;
      await pumpScreen(tester);
      await assignFun(tester);

      expect(find.textContaining('the rule could not be created'), findsOneWidget);
      expect(find.text('3 transactions categorized as Fun'), findsOneWidget);
    });

    Future<void> changeText(WidgetTester tester, String text) async {
      await tapText(tester, 'Change text');
      await tester.enterText(find.byType(TextField), text);
      await tapText(tester, 'Show matches');
    }

    testWidgets('with another text shows and categorizes what that finds', (tester) async {
      server.uncategorized = {...server.uncategorized, 'x1': 'Netflix Extra'};
      await pumpScreen(tester);
      await changeText(tester, 'netfl');
      expect(find.text('4 of 4 selected'), findsOneWidget);
      expect(createsRule(tester), isTrue);

      await assignFun(tester);
      expect(server.categorizations.single['grouping_key'], 'netfl');
      expect(server.categorizations.single['transaction_ids'], ['n1', 'n2', 'n3', 'x1']);

      // Nothing of it comes again
      expect(groupTitle('Bakery'), findsOneWidget);
      await tapText(tester, 'Skip');
      expect(groupTitle('Kiosk'), findsOneWidget);
      await tapText(tester, 'Skip');
      expect(find.text("That's all for now"), findsOneWidget);
    });

    testWidgets('a double tap closes only the dialog', (tester) async {
      await pumpScreen(tester);
      for (final button in ['Cancel', 'Show matches']) {
        await tapText(tester, 'Change text');
        final tap = tester.widget<TextButton>(find.widgetWithText(TextButton, button)).onPressed!;
        tap();
        tap();
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(QuickCategorizeScreen), findsOneWidget);
      }
    });

    testWidgets('keeps its text when another one finds nothing', (tester) async {
      await pumpScreen(tester);
      await changeText(tester, 'zzz');

      expect(find.textContaining('contains "zzz"'), findsOneWidget);
      expect(find.textContaining('expenses whose name contains "Netflix"'), findsOneWidget);
    });
  });

  testWidgets('tells which transactions changed in the meantime', (tester) async {
    server.changedElsewhere = {'n2'};
    await pumpScreen(tester);
    await assignFun(tester);

    expect(find.textContaining('1 transaction was left out'), findsOneWidget);
    expect(find.text('2 transactions categorized as Fun'), findsOneWidget);
    expect(groupTitle('Bakery'), findsOneWidget);
  });

  group('undo', () {
    testWidgets('brings the group back and publishes it', (tester) async {
      await pumpScreen(tester);
      await tapText(tester, 'Skip');
      await assignFun(tester);
      expect(groupTitle('Kiosk'), findsOneWidget);
      await tapText(tester, 'Undo');

      expect(groupTitle('Bakery'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
      expect(find.text('Categorization undone'), findsOneWidget);
      expect(find.text('6 uncategorized transactions remaining'), findsOneWidget);
      expect(publisher.published.last.$1, {'b1', 'b2'});
      expect(publisher.published.last.$2, isNull);
    });

    testWidgets('is gone once the server no longer takes it', (tester) async {
      await pumpScreen(tester);
      await assignFun(tester);
      server.before = (_) => _json({'error': 'undo_expired', 'message': 'x'}, 422);
      await tapText(tester, 'Undo');

      expect(find.text('This can no longer be undone'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
      expect(groupTitle('Bakery'), findsOneWidget);
    });

    testWidgets('stays when the server refuses for another reason', (tester) async {
      await pumpScreen(tester);
      await assignFun(tester);
      server.before = (_) => _json({'error': 'undo_failed', 'message': 'Locked'}, 422);
      await tapText(tester, 'Undo');

      expect(find.text('Could not undo the categorization'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
    });

    testWidgets('tells when the deleted rule has already run', (tester) async {
      server.ruleHadRun = true;
      await pumpScreen(tester);
      await assignFun(tester);
      await tapText(tester, 'Undo');

      expect(find.textContaining('The rule has already run'), findsOneWidget);
    });

    testWidgets('goes away when its answer got lost, with the right progress', (tester) async {
      await pumpScreen(tester);
      await assignFun(tester);
      expect(progress(tester), 0.5);
      server.after = (request) {
        if (request.method == 'POST') throw http.ClientException('lost');
        return null;
      };
      await tapText(tester, 'Undo');

      expect(find.text('Undo'), findsNothing);
      expect(progress(tester), 0);
      expect(find.text('6 uncategorized transactions remaining'), findsOneWidget);
      expect(publisher.unknownCount, 1);
    });
  });

  testWidgets('loads the list again when the answer got lost', (tester) async {
    await pumpScreen(tester);
    server.after = (request) {
      if (request.method == 'POST') throw http.ClientException('lost');
      return null;
    };
    await assignFun(tester);

    expect(server.categorizations, hasLength(1));
    expect(find.textContaining('The server did not answer'), findsOneWidget);
    expect(groupTitle('Netflix'), findsNothing);
    expect(groupTitle('Bakery'), findsOneWidget);
    expect(publisher.published, isEmpty);
    expect(publisher.unknownCount, 1);
  });

  testWidgets('does not offer old groups when that fails as well', (tester) async {
    await pumpScreen(tester);
    server.before = (_) => throw http.ClientException('offline');
    await assignFun(tester);

    expect(groupTitle('Netflix'), findsNothing);
    expect(find.textContaining('You are offline'), findsOneWidget);
    expect(find.text('Your last change may have been saved'), findsOneWidget);

    server.before = null;
    await tapText(tester, 'Try Again');
    expect(find.text('Your last change may have been saved'), findsNothing);
    expect(groupTitle('Netflix'), findsOneWidget);
  });

  testWidgets('keeps the group while the server is off', (tester) async {
    await pumpScreen(tester);
    server.before = (_) => throw refused;
    await assignFun(tester);

    expect(find.text('Sure cannot be reached at the moment. Nothing was saved. Please try again.'), findsOneWidget);
    expect(groupTitle('Netflix'), findsOneWidget);
    expect(publisher.unknownCount, 0);
  });

  testWidgets('keeps the group when the server refuses', (tester) async {
    await pumpScreen(tester);
    server.before = (_) => _json({'error': 'validation_failed', 'message': 'Unknown category id'}, 422);
    await assignFun(tester);

    expect(find.text('Unknown category id'), findsOneWidget);
    expect(groupTitle('Netflix'), findsOneWidget);
    expect(publisher.unknownCount, 0);
  });

  testWidgets('says when a categorization failed after the user left', (tester) async {
    final answer = Completer<http.Response?>();
    await pumpScreen(tester);
    server.before = (_) => answer.future;
    await tester.tap(find.widgetWithText(ActionChip, 'Fun'));
    await tester.pump();

    await leaveScreen(tester);
    answer.complete(_json({'error': 'validation_failed', 'message': 'Unknown category id'}, 422));
    await tester.pumpAndSettle();
    expect(find.text('Unknown category id'), findsOneWidget);
  });

  testWidgets('publishes a categorization finished after leaving', (tester) async {
    final answer = Completer<http.Response?>();
    await pumpScreen(tester);
    server.before = (_) => answer.future;
    await tester.tap(find.widgetWithText(ActionChip, 'Fun'));
    await tester.pump();
    Navigator.of(tester.element(find.byType(QuickCategorizeScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(publisher.closedCount, 1);

    answer.complete(null);
    await tester.pumpAndSettle();

    expect(publisher.published.single.$1, {'n1', 'n2', 'n3'});
    expect(find.text('Open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('instead of groups', () {
    testWidgets('a server without the endpoint gives a clear message', (tester) async {
      server.before = (_) => _json({'error': 'not_found', 'message': 'Transaction not found'}, 404);
      await pumpScreen(tester);
      expect(find.textContaining('The server does not offer this'), findsOneWidget);
    });

    testWidgets('an ended session asks to sign in', (tester) async {
      token = null;
      await pumpScreen(tester);
      expect(find.text('Session expired, sign in again'), findsWidgets);
      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('a server fault offers to try again', (tester) async {
      server.before = (_) => _json({'error': 'x', 'message': 'internal'}, 500);
      await pumpScreen(tester);
      expect(find.text('Could not load the transactions'), findsOneWidget);
    });

    testWidgets('nothing to do shows the end', (tester) async {
      server.uncategorized = {};
      await pumpScreen(tester);
      expect(find.text('All transactions are categorized'), findsOneWidget);
    });
  });
}
