import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_cache.dart';
import 'package:sure_mobile/fork/category_change_publisher.dart';
import 'package:sure_mobile/fork/category_creation.dart';
import 'package:sure_mobile/fork/category_edit_service.dart';
import 'package:sure_mobile/fork/category_form_screen.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';

import '../support/category_fakes.dart';
import '../support/messages.dart';
import 'support/transfer_fixtures.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  const food = {'id': 'food', 'name': 'Food'};
  const hobby = {'id': 'hobby', 'name': 'Hobby'};

  late FakeAuthProvider auth;
  late FakeCategoriesProvider categoriesProvider;
  late CategoryCache cache;
  late List<Map<String, String>> serverCategories;
  late List<http.Request> writes;
  late FutureOr<http.Response> Function() onWrite;
  late FutureOr<http.Response> Function() onList;
  late List<String> addedIds;
  late List<String> failuresAfterLeaving;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
    auth = FakeAuthProvider();
    categoriesProvider = FakeCategoriesProvider([])
      ..categories = [models.Category.fromJson(food)];
    cache = CategoryCache.instance;
    serverCategories = [food];
    writes = [];
    onWrite = () => _json(hobby, 201);
    onList = () => _json({'categories': serverCategories});
    addedIds = [];
    failuresAfterLeaving = [];
  });

  Future<void> openForm(WidgetTester tester) async {
    final client = MockClient((request) async {
      if (request.method == 'GET') return onList();
      writes.add(request);
      return onWrite();
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<CategoriesProvider>.value(value: categoriesProvider),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openNewCategoryForm(
                  context,
                  parents: const [],
                  onAdded: (added) => addedIds.addAll([for (final category in added) category.id]),
                  onFailedAfterLeaving: failuresAfterLeaving.add,
                  service: CategoryEditService(client: client),
                  publisher: CategoryChangePublisher(
                    categoriesProvider: categoriesProvider,
                    transactionsProvider: FakeTransactionsProvider([]),
                    database: FakeDatabase([]),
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
    await tester.enterText(find.byType(TextFormField).first, 'Hobby');
  }

  Future<void> tapSave(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
  }

  Iterable<String> cachedIds() => cache.categories.map((category) => category.id);

  testWidgets('a saved category is added and published beside the known ones', (tester) async {
    await openForm(tester);
    await tapSave(tester);
    await tester.pumpAndSettle();

    expect(find.byType(CategoryFormScreen), findsNothing);
    expect(addedIds, ['hobby']);
    expect(cachedIds(), ['food', 'hobby']);
    expect(categoriesProvider.calls, ['clear categories', 'fetch categories']);
    expect(auth.tokenRequests, 1);
  });

  testWidgets('it is added and published after the user left the form', (tester) async {
    final answer = Completer<http.Response>();
    onWrite = () => answer.future;
    await openForm(tester);
    await tapSave(tester);
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(CategoryFormScreen), findsNothing);
    expect(addedIds, isEmpty);

    answer.complete(_json(hobby, 201));
    await tester.pumpAndSettle();
    expect(addedIds, ['hobby']);
    expect(cachedIds(), ['food', 'hobby']);
  });

  testWidgets('a category whose answer got lost is found', (tester) async {
    onWrite = () {
      serverCategories = [food, hobby];
      throw http.ClientException('connection lost');
    };
    await openForm(tester);
    await tapSave(tester);
    await tester.pumpAndSettle();

    expect(find.text('No connection to the server'), findsOneWidget);
    expect(addedIds, ['hobby']);
    expect(cachedIds(), ['food', 'hobby']);
  });

  testWidgets('a list requested before a second save does not undo it', (tester) async {
    final slowList = Completer<http.Response>();
    onList = () => slowList.future;
    onWrite = () => throw http.ClientException('connection lost');
    await openForm(tester);
    await tapSave(tester);
    await tester.pump();

    onWrite = () => _json(hobby, 201);
    await tapSave(tester);
    await tester.pumpAndSettle();
    slowList.complete(_json({'categories': [food]}));
    await tester.pumpAndSettle();

    expect(writes, hasLength(2));
    expect(addedIds, ['hobby']);
    expect(cachedIds(), ['food', 'hobby']);
  });

  group('a category whose answer got lost, and whose name is then taken, is found', () {
    http.Response nameTaken() =>
        _json({'error': 'unprocessable_entity', 'message': 'Name taken'}, 422);

    Future<void> saveTwice(WidgetTester tester) async {
      onWrite = () {
        serverCategories = [food, hobby];
        throw http.ClientException('connection lost');
      };
      await openForm(tester);
      await tapSave(tester);
      await tester.pumpAndSettle();
      expect(addedIds, isEmpty);

      onList = () => _json({'categories': serverCategories});
      onWrite = nameTaken;
      await tapSave(tester);
      await tester.pumpAndSettle();
      expect(find.text('Name taken'), findsOneWidget);
    }

    testWidgets('after a failed list', (tester) async {
      onList = () => _json({'error': 'internal_server_error'}, 500);
      await saveTwice(tester);

      expect(addedIds, ['hobby']);
      expect(cachedIds(), ['food', 'hobby']);
    });

    testWidgets('while the first list is slow, which then changes nothing', (tester) async {
      final slowList = Completer<http.Response>();
      onList = () => slowList.future;
      await saveTwice(tester);
      expect(addedIds, ['hobby']);

      slowList.complete(_json({'categories': [food]}));
      await tester.pumpAndSettle();
      expect(addedIds, ['hobby']);
      expect(cachedIds(), ['food', 'hobby']);
    });

    testWidgets('by the slow first list when the second one fails', (tester) async {
      final slowList = Completer<http.Response>();
      onList = () => slowList.future;
      onWrite = () {
        serverCategories = [food, hobby];
        throw http.ClientException('connection lost');
      };
      await openForm(tester);
      await tapSave(tester);
      await tester.pumpAndSettle();
      onList = () => _json({'error': 'internal_server_error'}, 500);
      onWrite = nameTaken;
      await tapSave(tester);
      await tester.pumpAndSettle();
      expect(addedIds, isEmpty);

      slowList.complete(_json({'categories': serverCategories}));
      await tester.pumpAndSettle();
      expect(addedIds, ['hobby']);
      expect(cachedIds(), ['food', 'hobby']);
    });
  });

  testWidgets('a failure after the user left is handed over instead of shown', (tester) async {
    final answer = Completer<http.Response>();
    onWrite = () => answer.future;
    await openForm(tester);
    await tapSave(tester);
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    answer.complete(_json({'error': 'unprocessable_entity', 'message': 'Name taken'}, 422));
    await tester.pumpAndSettle();

    expect(failuresAfterLeaving, ['Name taken']);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a refused category keeps the form open and publishes nothing', (tester) async {
    onWrite = () => _json({'error': 'unprocessable_entity', 'message': 'Name taken'}, 422);
    await openForm(tester);
    await tapSave(tester);
    await tester.pumpAndSettle();

    expect(find.text('Name taken'), findsOneWidget);
    expect(failuresAfterLeaving, isEmpty);
    expect(addedIds, isEmpty);
    expect(cachedIds(), isEmpty);
  });

  testWidgets('an ended session is reported and sends nothing', (tester) async {
    auth.token = null;
    await openForm(tester);
    await tapSave(tester);
    await tester.pumpAndSettle();

    expectErrorInSaveBar(tester, 'Session expired, sign in again');
    expect(find.byType(CategoryFormScreen), findsOneWidget);
    expect(writes, isEmpty);
  });
}
