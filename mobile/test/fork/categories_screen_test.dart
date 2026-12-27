import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/categories_screen.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/category_cache.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/category_edit_service.dart';
import 'package:sure_mobile/fork/category_form_screen.dart';
import 'package:sure_mobile/fork/category_tile.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/fake_sqflite.dart';
import '../support/feedback.dart';
import '../support/messages.dart';
import '../support/refused_connection.dart';
import '../support/taps.dart';
import '../support/unsaved_edits.dart';
import 'support/transfer_fixtures.dart' show FakeAuthProvider;

class _RecordingPublisher extends CategoryChangePublisher {
  final List<CategoryReplacements> published = [];

  _RecordingPublisher({
    required super.categoriesProvider,
    required super.cache,
  }) : super(transactionsProvider: FakeTransactionsProvider([]), database: FakeDatabase([]));

  @override
  Future<void> publish({
    required String accessToken,
    required List<models.Category> categories,
    required CategoryReplacements replacements,
  }) {
    published.add(replacements);
    return super.publish(
      accessToken: accessToken,
      categories: categories,
      replacements: replacements,
    );
  }
}

Map<String, dynamic> _category(
  String id,
  String name, {
  Map<String, dynamic>? parent,
  int subcategories = 0,
  String color = '#e99537',
}) {
  return {
    'id': id,
    'name': name,
    'color': color,
    'icon': 'shapes',
    'parent': parent,
    'subcategories_count': subcategories,
  };
}

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// Answers like the server, and lets a test answer the writes.
class _Server {
  List<Map<String, dynamic>> categories = [
    _category('food', 'Food', subcategories: 1),
    _category('groceries', 'Groceries', parent: {'id': 'food', 'name': 'Food'}),
    _category('travel', 'Travel'),
  ];
  final List<http.Request> writes = [];
  FutureOr<http.Response> Function(http.Request) onWrite = (_) => http.Response('', 204);

  /// Answers with the category list as an older server does when null.
  Map<String, Object>? lock;

  /// Answers instead of the category list when set.
  FutureOr<http.Response> Function()? onList;

  void remove(String id) => categories = categories.where((c) => c['id'] != id).toList();

  http.Response list() => _json({
        'categories': categories,
        'pagination': {'page': 1, 'total_pages': 1},
      });

  late final client = MockClient((request) async {
    if (request.method != 'GET') {
      writes.add(request);
      return onWrite(request);
    }
    final knownLock = lock;
    if (knownLock != null && request.url.path.endsWith('/lock')) return _json(knownLock);
    if (request.url.path.endsWith('/transactions')) {
      return _json({
        'transactions': <Object>[],
        'pagination': {'total_count': 7},
      });
    }
    return onList?.call() ?? list();
  });
}

void main() {
  late Object refused;
  setUpAll(() async => refused = await refusedConnection());

  late _Server server;
  late String? token;
  late CategoryCache cache;
  late FakeCategoriesProvider categoriesProvider;
  late _RecordingPublisher publisher;
  late BankSyncController bankSync;
  late SurePullClock surePull;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    token = 'token';
    FakeSqflite.install();
    Session.reset();
    cache = CategoryCache.instance;
    categoriesProvider = FakeCategoriesProvider([])
      ..categories = server.categories.map(models.Category.fromJson).toList();
    publisher = _RecordingPublisher(categoriesProvider: categoriesProvider, cache: cache);
    bankSync = BankSyncController(
      service: BankSyncService(),
      accessToken: () async => null,
      refreshData: () async {},
      isOnline: () => false,
    );
    surePull = SurePullClock(SyncService());
  });

  tearDown(() {
    bankSync.dispose();
    surePull.dispose();
  });

  Future<void> pumpScreen(WidgetTester tester, [http.Client? client]) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => FakeAuthProvider()),
          ChangeNotifierProvider<CategoriesProvider>.value(value: categoriesProvider),
          ChangeNotifierProvider<TransactionsProvider>(create: (_) => FakeTransactionsProvider([])),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: bankSync),
              ChangeNotifierProvider.value(value: surePull),
            ],
            child: CategoriesScreen(
              service: CategoryEditService(client: client ?? server.client),
              cache: cache,
              publisher: publisher,
              accessTokenLoader: () async => token,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder deleteButtonOf(String name) => find.descendant(
        of: find.ancestor(of: find.text(name), matching: find.byType(ListTile)),
        matching: find.byTooltip('Delete'),
      );

  Finder dialogText(String text) =>
      find.descendant(of: find.byType(AlertDialog), matching: find.textContaining(text));

  testWidgets('lists subcategories below their parent and searches', (tester) async {
    await pumpScreen(tester);

    final tops = [
      for (final name in ['Food', 'Groceries', 'Travel']) tester.getTopLeft(find.text(name)),
    ];
    expect(tops[0].dy, lessThan(tops[1].dy));
    expect(tops[1].dy, lessThan(tops[2].dy));
    expect(tops[1].dx, greaterThan(tops[0].dx));

    await tester.enterText(find.byType(TextField), 'trav');
    await tester.pump();
    expect(find.text('Travel'), findsOneWidget);
    expect(find.text('Food'), findsNothing);

    await tester.enterText(find.byType(TextField), 'nothing like it');
    await tester.pump();
    expect(find.text('No categories found'), findsOneWidget);
  });

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
  }

  Future<void> chooseFromMenu(WidgetTester tester, String entry) async {
    await openMenu(tester);
    await tester.tap(find.text(entry));
    await tester.pumpAndSettle();
  }

  testWidgets('deletes all after saying how many and what becomes of the transactions',
      (tester) async {
    server.onWrite = (_) {
      server.categories = [];
      return http.Response('', 204);
    };
    await pumpScreen(tester);

    await chooseFromMenu(tester, 'Delete all');
    expect(dialogText('Delete all 3 categories?'), findsOneWidget);
    expect(dialogText('All transactions stay, but become uncategorized.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);

    await openMenu(tester);
    expect(find.text('Add default categories'), findsNothing);
    await tester.tap(find.text('Delete all'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    final request = server.writes.single;
    expect('${request.method} ${request.url.path}', 'DELETE /api/v1/categories/all');
    expect(request.url.queryParameters, {'count': '3'});
    expect(publisher.published.single, {'food': null, 'groceries': null, 'travel': null});
    expect(find.text('Food'), findsNothing);
    expectPlainMessage(tester, 'All categories deleted');
  });

  testWidgets('asks again with the new number when the list has changed meanwhile',
      (tester) async {
    server.onWrite = (request) {
      final isOutdated = request.url.queryParameters['count'] != '${server.categories.length}';
      if (isOutdated) return _json({'error': 'count_changed', 'message': 'Changed'}, 409);
      server.categories = [];
      return http.Response('', 204);
    };
    await pumpScreen(tester);
    server.categories = [...server.categories, _category('fun', 'Fun')];

    await chooseFromMenu(tester, 'Delete all');
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(dialogText('Delete all 4 categories?'), findsOneWidget);
    expect(publisher.published.expand((replacements) => replacements.keys), isEmpty);
    expect(find.text('Fun'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(server.writes.map((request) => request.url.queryParameters['count']), ['3', '4']);
    expect(publisher.published.last.keys, ['food', 'groceries', 'travel', 'fun']);
    expect(find.text('Fun'), findsNothing);
  });

  testWidgets('does not ask again when the changed list cannot be loaded', (tester) async {
    server.onWrite = (_) {
      server.onList = () => _json({'error': 'internal_server_error'}, 500);
      return _json({'error': 'count_changed', 'message': 'Changed'}, 409);
    };
    await pumpScreen(tester);

    await chooseFromMenu(tester, 'Delete all');
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expectErrorMessage(tester, 'Could not load the categories');
  });

  testWidgets('a guest only sees the categories', (tester) async {
    server.lock = {'locked': false, 'can_change': false, 'can_edit': false};
    await pumpScreen(tester);

    expect(find.text('Food'), findsOneWidget);
    expect(find.byTooltip('More actions'), findsNothing);
    expect(find.byTooltip('New category'), findsNothing);
    expect(tester.widget<IconButton>(
      find.ancestor(of: find.byIcon(Icons.merge), matching: find.byType(IconButton)),
    ).onPressed, isNull);
    await tester.tap(find.text('Travel'));
    await tester.pumpAndSettle();
    expect(find.byType(CategoryFormScreen), findsNothing);
  });

  testWidgets('an older server or missing rights keep all categories', (tester) async {
    await pumpScreen(tester);

    for (final (answer, message) in [
      (
        _json({'error': 'record_not_found', 'message': 'Category not found'}, 404),
        'The server cannot change categories from the app yet',
      ),
      (_json({'error': 'forbidden', 'message': 'Guests cannot do this'}, 403), 'Guests cannot do this'),
    ]) {
      server.onWrite = (_) => answer;
      await chooseFromMenu(tester, 'Delete all');
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expectErrorMessage(tester, message);
      ScaffoldMessenger.of(tester.element(find.text('Food'))).removeCurrentSnackBar();
      await tester.pumpAndSettle();
    }
    expect(find.text('Food'), findsOneWidget);
    expect(publisher.published, isEmpty);
  });

  testWidgets('adds the default categories to an empty list', (tester) async {
    server
      ..categories = []
      ..onWrite = (_) {
        server.categories = [_category('fun', 'Entertainment')];
        return http.Response('', 204);
      };
    await pumpScreen(tester);

    await openMenu(tester);
    final deleteAll = tester.widget<PopupMenuItem<Object?>>(
      find.ancestor(
        of: find.text('Delete all'),
        matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
      ),
    );
    expect(deleteAll.enabled, isFalse);
    await tester.tap(find.text('Add default categories'));
    await tester.pumpAndSettle();

    final request = server.writes.single;
    expect('${request.method} ${request.url.path}', 'POST /api/v1/categories/defaults');
    expect(find.text('Entertainment'), findsOneWidget);
    expect(cache.categories.map((category) => category.id), ['fun']);
  });

  testWidgets('an admin locks new categories and allows them again', (tester) async {
    server
      ..lock = {'locked': false, 'can_change': true}
      ..onWrite = (request) => _json({...jsonDecode(request.body) as Map, 'can_change': true});
    await pumpScreen(tester);
    expect(find.byTooltip('New category'), findsOneWidget);

    await chooseFromMenu(tester, 'Lock category creation');
    expect('${server.writes.single.method} ${server.writes.single.url.path}',
        'PATCH /api/v1/categories/lock');
    expect(jsonDecode(server.writes.single.body), {'locked': true});
    expect(find.textContaining('Category creation is locked.'), findsOneWidget);
    expect(find.byTooltip('New category'), findsNothing);

    await chooseFromMenu(tester, 'Unlock category creation');
    expect(jsonDecode(server.writes.last.body), {'locked': false});
    expect(find.textContaining('Category creation is locked.'), findsNothing);
    expect(find.byTooltip('New category'), findsOneWidget);
  });

  testWidgets('others see the lock without a way to change it', (tester) async {
    server.lock = {'locked': true, 'can_change': false};
    await pumpScreen(tester);

    expect(find.textContaining('Category creation is locked.'), findsOneWidget);
    await openMenu(tester);
    expect(find.text('Delete all'), findsOneWidget);
    expect(find.text('Unlock category creation'), findsNothing);
  });

  testWidgets('a form tells above its button that the session ended', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    token = null;
    await tester.enterText(find.byType(TextFormField).first, 'Garden');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expectErrorInSaveBar(tester, 'Session expired, sign in again');
    expect(server.writes, isEmpty);
  });

  testWidgets('creates a category', (tester) async {
    final created = _category('new', 'Hobby');
    server.onWrite = (_) {
      server.categories = [...server.categories, created];
      return _json(created, 201);
    };
    await pumpScreen(tester);

    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Enter a name'), findsOneWidget);
    expect(server.writes, isEmpty);

    await tester.enterText(find.byType(TextFormField).first, ' Hobby ');
    await tester.tap(find.byTooltip('#61c9ea'));
    await tapControl(tester, find.text('Icon'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('ambulance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(server.writes.single.method, 'POST');
    expect(jsonDecode(server.writes.single.body), {
      'category': {'name': 'Hobby', 'color': '#61c9ea', 'icon': 'ambulance', 'parent_id': null},
    });
    expect(find.byType(CategoryFormScreen), findsNothing);
    expect(find.text('Hobby'), findsOneWidget);
    expect(publisher.published.single.keys, ['new']);
  });

  final parentField = find.widgetWithText(RecurringTapField, 'Parent category');
  Finder parentNamed(String name) =>
      find.descendant(of: parentField, matching: find.text(name));
  final parentTileInField =
      find.descendant(of: parentField, matching: find.byType(CategoryAvatar));
  Finder parentTile(String name) =>
      find.descendant(of: find.byType(BottomSheet), matching: find.text(name));

  Future<void> openParents(WidgetTester tester) async {
    await tester.tap(parentField);
    await tester.pumpAndSettle();
  }

  testWidgets('a category gets a parent and its color', (tester) async {
    server.categories = [
      _category('food', 'Food', subcategories: 1, color: '#4da568'),
      _category('groceries', 'Groceries', parent: {'id': 'food', 'name': 'Food'}),
      _category('home', 'Home'),
      _category('travel', 'Travel'),
    ];
    categoriesProvider.categories = server.categories.map(models.Category.fromJson).toList();
    server.onWrite =
        (_) => _json(_category('travel', 'Travel', parent: {'id': 'food', 'name': 'Food'}));
    await pumpScreen(tester);
    await tester.tap(find.text('Travel'));
    await tester.pumpAndSettle();
    expect(parentNamed('None'), findsOneWidget);
    expect(tester.widget<CategoryAvatar>(parentTileInField).category, isNull);

    await openParents(tester);
    expect(find.text('Choose parent category'), findsOneWidget);
    expect(find.byType(NewCategoryTile), findsNothing);
    final offered = tester.widgetList<CategoryTile>(find.byType(CategoryTile));
    expect(offered.map((tile) => tile.category?.name), ['None', 'Food', 'Home']);
    expect(offered.map((tile) => tile.selected), [true, false, false]);

    await tapControl(tester, parentTile('Food'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(parentNamed('Food'), findsOneWidget);
    expect(tester.widget<CategoryAvatar>(parentTileInField).category?.id, 'food');
    expect(find.byTooltip('#e99537'), findsNothing);
    expect(
      tester.widget<CategoryAvatar>(find.byType(CategoryAvatar).first).category?.color,
      '#4da568',
    );

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((jsonDecode(server.writes.single.body)['category'] as Map)['parent_id'], 'food');
  });

  testWidgets('dismissing the parents keeps the choice', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();
    expect(parentNamed('Food'), findsOneWidget);

    await openParents(tester);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(parentNamed('Food'), findsOneWidget);
  });

  testWidgets('another parent counts as an unsaved edit', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Travel'));
    await tester.pumpAndSettle();
    await openParents(tester);
    await tapControl(tester, parentTile('Food'));
    await tester.pumpAndSettle();

    await expectQuestionBeforeLeaving(tester, find.byType(CategoryFormScreen));
  });

  testWidgets('a subcategory can lose its parent', (tester) async {
    server.onWrite = (_) => _json(_category('groceries', 'Groceries'));
    await pumpScreen(tester);

    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('#e99537'), findsNothing);

    await openParents(tester);
    await tapControl(tester, parentTile('None'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('#e99537'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final body = jsonDecode(server.writes.single.body)['category'] as Map;
    expect(server.writes.single.method, 'PATCH');
    expect(body['parent_id'], isNull);
    expect(body.containsKey('parent_id'), isTrue);
  });

  testWidgets('a category with subcategories is offered no parent', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();

    expect(parentField, findsNothing);
    expect(
      find.text('A category with subcategories cannot have a parent category.'),
      findsOneWidget,
    );
  });

  testWidgets('a color from outside the palette stays selectable', (tester) async {
    categoriesProvider.hasFetched = false;
    server.categories = [_category('odd', 'Odd', color: '#123456')];
    await pumpScreen(tester);

    await tester.tap(find.text('Odd'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('#123456'), findsOneWidget);
  });

  testWidgets('the form keeps the input when the server refuses it', (tester) async {
    server.onWrite = (_) => _json({
          'error': 'unprocessable_entity',
          'message': 'Name has already been taken',
          'errors': ['Name has already been taken'],
        }, 422);
    await pumpScreen(tester);

    await tester.tap(find.text('Travel'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Food');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Name has already been taken'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Food'), findsOneWidget);
    expect(publisher.published, isEmpty);
  });

  testWidgets('a quick save closes the form without an error', (tester) async {
    final answer = Completer<http.Response>();
    server.onWrite = (_) => answer.future;
    await pumpScreen(tester);
    await tester.tap(find.text('Travel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump();
    answer.complete(_json(_category('travel', 'Travel')));
    await tester.pumpAndSettle();

    expect(find.byType(CategoryFormScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deletes and leaves the transactions uncategorized', (tester) async {
    server.onWrite = (_) {
      server.categories = server.categories.where((c) => c['id'] != 'travel').toList();
      return http.Response('', 204);
    };
    await pumpScreen(tester);

    await tester.tap(deleteButtonOf('Travel'));
    await tester.pumpAndSettle();
    expect(dialogText('Delete "Travel"?'), findsOneWidget);
    expect(dialogText('7 transactions'), findsOneWidget);
    expect(dialogText('subcategories'), findsNothing);
    expect(dialogText('Uncategorized'), findsOneWidget);

    await tester.tap(dialogText('Cancel'));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);

    await tester.tap(deleteButtonOf('Travel'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(server.writes.single.method, 'DELETE');
    expect(server.writes.single.url.queryParameters, isEmpty);
    expect(find.text('Travel'), findsNothing);
    expect(publisher.published, [
      {'travel': null},
    ]);
  });

  testWidgets('deletes with a replacement', (tester) async {
    await pumpScreen(tester);

    await tester.tap(deleteButtonOf('Food'));
    await tester.pumpAndSettle();
    expect(dialogText('subcategories stay'), findsOneWidget);

    await tester.tap(dialogText('Uncategorized'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final offered = tester.widgetList<CategoryTile>(find.byType(CategoryTile));
    expect(offered.map((tile) => tile.category?.name), isNot(contains('Food')));
    await tapControl(tester, find.descendant(of: sheet, matching: find.text('Travel')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(server.writes.single.url.queryParameters, {'replacement_category_id': 'travel'});
    expect(publisher.published.single['food']?.id, 'travel');
  });

  testWidgets('merges the selected categories after naming them', (tester) async {
    server.onWrite = (_) => _json(_category('travel', 'Travel', subcategories: 1));
    await pumpScreen(tester);

    await tester.tap(find.byTooltip('Merge categories'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Choose target')).onPressed,
      isNull,
    );

    await tester.tap(find.text('Food'));
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.text('Choose target'));
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    expect(find.descendant(of: sheet, matching: find.text('Uncategorized')), findsNothing);
    expect(find.descendant(of: sheet, matching: find.text('Groceries')), findsNothing);
    await tapControl(tester, find.descendant(of: sheet, matching: find.text('Travel')));
    await tester.pumpAndSettle();

    expect(dialogText('Merge into "Travel"?'), findsOneWidget);
    expect(dialogText('• Food'), findsOneWidget);
    expect(server.writes, isEmpty);
    await tester.tap(find.widgetWithText(TextButton, 'Merge'));
    await tester.pumpAndSettle();

    expect(server.writes.single.url.path, '/api/v1/categories/merge');
    expect(jsonDecode(server.writes.single.body), {
      'target_id': 'travel',
      'source_ids': ['food'],
    });
    expect(publisher.published.single['food']?.id, 'travel');
    expect(find.text('Choose target'), findsNothing);
  });

  testWidgets('says so when the server lacks the endpoints', (tester) async {
    server.onWrite = (_) => _json({'status': 404, 'error': 'Not Found'}, 404);
    await pumpScreen(tester);

    await tester.tap(deleteButtonOf('Travel'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(find.text('The server cannot change categories from the app yet'), findsOneWidget);
    expect(find.text('Travel'), findsOneWidget);
    expect(publisher.published, isEmpty);
  });

  testWidgets('opens offline from the last loaded list with actions disabled', (tester) async {
    await pumpScreen(tester);
    await tester.pumpWidget(const SizedBox());

    await pumpScreen(tester, MockClient((_) async => throw http.ClientException('offline')));

    expect(find.text('Offline, showing the last loaded list'), findsOneWidget);
    expect(find.text('Travel'), findsOneWidget);
    expect(find.byTooltip('New category'), findsNothing);
    final delete = tester.widget<IconButton>(
      find.ancestor(of: find.byIcon(Icons.delete_outline), matching: find.byType(IconButton)).first,
    );
    expect(delete.onPressed, isNull);
  });

  testWidgets('offers a retry when nothing could be loaded', (tester) async {
    var isDown = true;
    final client = MockClient((_) async {
      if (isDown) return _json({'error': 'internal_server_error'}, 500);
      return _json({'categories': server.categories});
    });
    await pumpScreen(tester, client);
    expect(find.text('Could not load the categories'), findsWidgets);

    isDown = false;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();

    expect(find.text('Travel'), findsOneWidget);
  });

  testWidgets('shows that there are no categories', (tester) async {
    server.categories = [];
    await pumpScreen(tester);

    expect(find.text('No categories found'), findsOneWidget);
  });

  Future<void> confirmDeletionOfTravel(WidgetTester tester) async {
    await tester.tap(deleteButtonOf('Travel'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
  }

  group('leaving the form while it saves', () {
    // The screen below shows a running progress bar, which never settles
    const beforeTheFormIsGone = Duration(milliseconds: 50);
    const afterTheFormIsGone = Duration(seconds: 1);

    Future<Completer<http.Response>> saveAndGoBack(WidgetTester tester) async {
      final answer = Completer<http.Response>();
      server.onWrite = (_) => answer.future;
      await pumpScreen(tester);

      await tester.tap(find.text('Travel'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Trips');
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pageBack();
      await tester.pump();
      return answer;
    }

    for (final wait in [beforeTheFormIsGone, afterTheFormIsGone]) {
      testWidgets('publishes an answer after $wait', (tester) async {
        final answer = await saveAndGoBack(tester);
        await tester.pump(wait);

        final renamed = _category('travel', 'Trips');
        server.categories = [...server.categories.take(2), renamed];
        answer.complete(_json(renamed));
        await tester.pumpAndSettle();

        expect(find.byType(CategoryFormScreen), findsNothing);
        expect(find.byType(CategoriesScreen), findsOneWidget);
        expect(find.text('Trips'), findsOneWidget);
        expect(publisher.published.single['travel']?.name, 'Trips');
      });
    }

    testWidgets('a second tap on save sends nothing', (tester) async {
      final answer = Completer<http.Response>();
      server.onWrite = (_) => answer.future;
      await pumpScreen(tester);
      await tester.tap(find.text('Travel'));
      await tester.pumpAndSettle();

      final save = tester.widget<FilledButton>(find.byType(FilledButton)).onPressed!;
      save();
      save();
      await tester.pump();
      expect(spinnerIn<FilledButton>('Save'), findsOneWidget);
      answer.complete(_json(_category('travel', 'Travel')));
      await tester.pumpAndSettle();
      expect(server.writes, hasLength(1));
    });

    testWidgets('still says when it failed', (tester) async {
      final answer = await saveAndGoBack(tester);
      await tester.pump(afterTheFormIsGone);

      answer.complete(_json({'error': 'unprocessable_entity', 'message': 'Name taken'}, 422));
      await tester.pumpAndSettle();

      expect(find.text('Name taken'), findsOneWidget);
      expect(find.byType(CategoriesScreen), findsOneWidget);
      expect(publisher.published, isEmpty);
    });
  });

  testWidgets('shows a running deletion, and its failure after the user left', (tester) async {
    final answer = Completer<http.Response>();
    server.onWrite = (_) => answer.future;
    await pumpScreen(tester);
    await tester.tap(deleteButtonOf('Travel'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await pumpAnimations(tester);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await leaveScreen(tester);
    answer.complete(_json({'error': 'unprocessable_entity', 'message': 'Still in use'}, 422));
    await tester.pumpAndSettle();
    expect(find.text('Still in use'), findsOneWidget);
  });

  testWidgets('publishes when the user left the screen during a deletion', (tester) async {
    final answer = Completer<http.Response>();
    server.onWrite = (_) => answer.future;
    await pumpScreen(tester);
    await tester.tap(deleteButtonOf('Travel'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pump();

    await tester.pumpWidget(const SizedBox());
    server.remove('travel');
    answer.complete(http.Response('', 204));
    await tester.pumpAndSettle();

    expect(publisher.published, [
      {'travel': null},
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the form keeps a new category while the server is off', (tester) async {
    server.onWrite = (_) => throw refused;
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Hobby');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Sure cannot be reached at the moment. Nothing was saved. Please try again.'), findsOneWidget);
    expect(find.text('Hobby'), findsWidgets);

    server.onWrite = (_) => _json(_category('new', 'Hobby'), 201);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNothing);
  });

  group('when the answer gets lost', () {
    testWidgets('a deletion that happened is published', (tester) async {
      server.onWrite = (_) {
        server.remove('travel');
        throw http.ClientException('connection lost');
      };
      await pumpScreen(tester);
      await confirmDeletionOfTravel(tester);

      expect(find.text('Travel'), findsNothing);
      expect(publisher.published, [
        {'travel': null},
      ]);
    });

    testWidgets('a deletion that did not happen is not', (tester) async {
      server.onWrite = (_) => throw http.ClientException('connection lost');
      await pumpScreen(tester);
      await confirmDeletionOfTravel(tester);

      expect(find.text('Travel'), findsOneWidget);
      expect(publisher.published, isEmpty);
    });

    testWidgets('a deletion is published once the server can be reached again', (tester) async {
      server.onWrite = (_) {
        server.remove('travel');
        server.onList = () => throw http.ClientException('offline');
        throw http.ClientException('offline');
      };
      await pumpScreen(tester);
      await confirmDeletionOfTravel(tester);
      expect(publisher.published, isEmpty);

      await tester.pumpWidget(const SizedBox());
      server.onList = null;
      await pumpScreen(tester);

      expect(publisher.published, [
        {'travel': null},
      ]);
    });

    testWidgets('a new category reaches the other screens', (tester) async {
      server.onWrite = (_) {
        server.categories = [...server.categories, _category('new', 'Hobby')];
        throw http.ClientException('connection lost');
      };
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('New category'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Hobby');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('No connection to the server'), findsOneWidget);
      expect(publisher.published, hasLength(1));
      expect(categoriesProvider.calls, contains('fetch categories'));
      expect(cache.categories.map((c) => c.id), contains('new'));
    });
  });

  testWidgets('a failed reload after a deletion does not bring the category back', (tester) async {
    server.onWrite = (_) {
      server.onList = () => _json({'error': 'internal_server_error'}, 500);
      return http.Response('', 204);
    };
    await pumpScreen(tester);
    await confirmDeletionOfTravel(tester);

    expect(find.text('Travel'), findsNothing);
    expect(find.text('Food'), findsOneWidget);
    expect(cache.categories.map((c) => c.id), ['food', 'groceries']);
    expect(publisher.published, [
      {'travel': null},
    ]);
  });

  group('a category created in the picker of a deletion', () {
    Future<void> createWhileDeleting(WidgetTester tester) async {
      server.onWrite = (request) {
        if (request.method == 'POST') return _json(_category('new', 'Hobby'), 201);
        server.onList = () => _json({'error': 'internal_server_error'}, 500);
        return http.Response('', 204);
      };
      await pumpScreen(tester);
      await tester.tap(deleteButtonOf('Travel'));
      await tester.pumpAndSettle();
      await tester.tap(dialogText('Uncategorized'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(NewCategoryTile));
      await tester.tap(find.byType(NewCategoryTile));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Hobby');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    // The picker makes a service of its own
    Future<void> withServer(Future<void> Function() body) =>
        http.runWithClient(body, () => server.client);

    testWidgets('stays when the reload afterwards fails', (tester) async {
      await withServer(() async {
        await createWhileDeleting(tester);
        await tapControl(tester, 
          find.descendant(of: find.byType(BottomSheet), matching: find.text('Hobby')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, 'Delete'));
        await tester.pumpAndSettle();

        expect(server.writes.last.url.queryParameters, {'replacement_category_id': 'new'});
        expect(find.text('Travel'), findsNothing);
        expect(find.text('Hobby'), findsOneWidget);
        expect(cache.categories.map((c) => c.id), ['food', 'groceries', 'new']);
      });
    });

    /// Leaves the form while it saves, picks Food and confirms the deletion.
    Future<Completer<http.Response>> deleteBeforeItIsCreated(WidgetTester tester) async {
      final created = Completer<http.Response>();
      await pumpScreen(tester);
      final listed = server.onWrite;
      server.onWrite =
          (request) => request.method == 'POST' ? created.future : listed(request);
      await tester.tap(deleteButtonOf('Travel'));
      await tester.pumpAndSettle();
      await tester.tap(dialogText('Uncategorized'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(NewCategoryTile));
      await tester.tap(find.byType(NewCategoryTile));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Hobby');
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      return created;
    }

    testWidgets('is listed when its answer comes after the dialog closed', (tester) async {
      await withServer(() async {
        final created = await deleteBeforeItIsCreated(tester);
        await tester.tap(dialogText('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Hobby'), findsNothing);

        created.complete(_json(_category('new', 'Hobby'), 201));
        await tester.pumpAndSettle();
        expect(find.text('Hobby'), findsOneWidget);
      });
    });

    testWidgets('does not bring back what was deleted before its answer came', (tester) async {
      server.onWrite = (_) {
        server.onList = () => _json({'error': 'internal_server_error'}, 500);
        return http.Response('', 204);
      };
      await withServer(() async {
        final created = await deleteBeforeItIsCreated(tester);
        await tester.tap(find.widgetWithText(TextButton, 'Delete'));
        await tester.pumpAndSettle();
        expect(find.text('Travel'), findsNothing);

        created.complete(_json(_category('new', 'Hobby'), 201));
        await tester.pumpAndSettle();
        expect(find.text('Hobby'), findsOneWidget);
        expect(find.text('Travel'), findsNothing);
        expect(cache.categories.map((c) => c.id), ['food', 'groceries', 'new']);
      });
    });

    testWidgets('stays when the list that is loading was requested before', (tester) async {
      server.onWrite = (_) {
        server.remove('travel');
        return http.Response('', 204);
      };
      await withServer(() async {
        final created = await deleteBeforeItIsCreated(tester);
        final slowList = Completer<http.Response>();
        server.onList = () => slowList.future;
        await tester.tap(find.widgetWithText(TextButton, 'Delete'));
        await pumpAnimations(tester);

        created.complete(_json(_category('new', 'Hobby'), 201));
        await pumpAnimations(tester);
        slowList.complete(server.list());
        await tester.pumpAndSettle();

        expect(find.text('Hobby'), findsOneWidget);
        expect(find.text('Travel'), findsNothing);
        expect(cache.categories.map((c) => c.id), ['food', 'groceries', 'new']);
      });
    });

    testWidgets('is listed when the deletion is cancelled', (tester) async {
      await withServer(() async {
        await createWhileDeleting(tester);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await tester.tap(dialogText('Cancel'));
        await tester.pumpAndSettle();

        expect(server.writes.map((request) => request.method), ['POST']);
        expect(find.text('Hobby'), findsOneWidget);
        expect(find.text('Travel'), findsOneWidget);
      });
    });
  });

  testWidgets('a deletion reaches the other screens before the list is loaded again',
      (tester) async {
    await pumpScreen(tester);
    server.onList = () => Completer<http.Response>().future;
    await tester.tap(deleteButtonOf('Travel'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pump(const Duration(seconds: 1));

    expect(categoriesProvider.calls, contains('clear categories'));
    expect(cache.categories.map((c) => c.id), ['food', 'groceries']);
    // Lets the request time out
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
  });

  testWidgets('a list requested before a deletion does not bring the category back',
      (tester) async {
    await pumpScreen(tester);
    final outdated = server.list();
    final slowList = Completer<http.Response>();
    server.onList = () => slowList.future;
    await tester.fling(find.text('Food'), const Offset(0, 400), 1000);
    await tester.pump(const Duration(seconds: 1));

    server.onWrite = (_) {
      server.remove('travel');
      server.onList = null;
      return http.Response('', 204);
    };
    await tester.tap(deleteButtonOf('Travel'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pump(const Duration(seconds: 1));
    slowList.complete(outdated);
    await tester.pumpAndSettle();

    expect(find.text('Travel'), findsNothing);
    expect(cache.categories.map((c) => c.id), ['food', 'groceries']);
    expect(publisher.published, hasLength(1));
  });

  testWidgets('leaving a category asks only when something was edited', (tester) async {
    final form = find.byType(CategoryFormScreen);
    await pumpScreen(tester);
    await tester.tap(find.text('Travel'));
    await tester.pumpAndSettle();
    await expectNoQuestionBeforeLeaving(tester, form);

    await tester.tap(find.text('Travel'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Trips');
    await tester.pump();
    await expectQuestionBeforeLeaving(tester, form);
  });
}
