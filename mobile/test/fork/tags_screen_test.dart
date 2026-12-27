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
import 'package:sure_mobile/fork/list_page_parts.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/fork/tag_cache.dart';
import 'package:sure_mobile/fork/tag_change_publisher.dart';
import 'package:sure_mobile/fork/tag_edit_service.dart';
import 'package:sure_mobile/fork/tag_form_screen.dart';
import 'package:sure_mobile/fork/tags_screen.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/transaction_tag.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/feedback.dart';
import '../support/messages.dart';
import '../support/tag_fakes.dart';
import '../support/taps.dart';
import '../support/unsaved_edits.dart';

Map<String, dynamic> _tag(String id, String name, {String color = '#e99537'}) =>
    {'id': id, 'name': name, 'color': color};

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// Answers like the server, and lets a test answer the writes.
class _Server {
  List<Map<String, dynamic>> tags = [_tag('work', 'Work'), _tag('trip', 'Trip')];
  final List<http.Request> writes = [];
  FutureOr<http.Response> Function(http.Request) onWrite = (_) => http.Response('', 204);

  /// Answers instead of the tag list when set.
  FutureOr<http.Response> Function()? onList;

  void remove(String id) => tags = tags.where((tag) => tag['id'] != id).toList();

  late final client = MockClient((request) async {
    if (request.method != 'GET') {
      writes.add(request);
      return onWrite(request);
    }
    if (request.url.path.endsWith('/transactions')) {
      return _json({
        'transactions': <Object>[],
        'pagination': {'total_count': 7},
      });
    }
    return onList?.call() ?? _json(tags);
  });
}

void main() {
  late _Server server;
  late TagCache cache;
  late FakeDatabase database;
  late List<String> calls;
  late String? token;
  late BankSyncController bankSync;
  late SurePullClock surePull;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    cache = TagCache();
    calls = [];
    token = 'token';
    database = FakeDatabase([
      {'local_id': '1', 'tag_ids': '["trip"]', 'tag_names': '["Trip"]'},
    ]);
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

  Object? cachedTagIds() => database.rows['1']?['tag_ids'];

  Future<void> pumpScreen(WidgetTester tester, {bool settles = true}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final service = TagEditService(client: server.client);
    await tester.pumpWidget(
      MaterialApp(
        theme: SureTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: bankSync),
            ChangeNotifierProvider.value(value: surePull),
          ],
          child: TagsScreen(
            service: service,
            cache: cache,
            publisher: TagChangePublisher(
              tagsProvider: FakeTagsProvider(calls),
              transactionsProvider: FakeTransactionsProvider(calls),
              service: service,
              cache: cache,
              database: database,
            ),
            accessTokenLoader: () async => token,
          ),
        ),
      ),
    );
    settles ? await tester.pumpAndSettle() : await pumpAnimations(tester);
  }

  Finder deleteButtonOf(String name) => find.descendant(
        of: find.widgetWithText(ListTile, name),
        matching: find.byTooltip('Delete'),
      );

  Finder dialogText(String text) =>
      find.descendant(of: find.byType(AlertDialog), matching: find.textContaining(text));

  Future<void> openDeletionOf(WidgetTester tester, String name) async {
    await tester.tap(deleteButtonOf(name));
    await tester.pumpAndSettle();
  }

  Future<void> chooseReplacement(WidgetTester tester, String name) async {
    await tapControl(tester, find.text('No other tag'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  Future<void> confirmDeletion(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
  }

  testWidgets('lists the tags by name and searches', (tester) async {
    await pumpScreen(tester);

    expect(
      tester.getTopLeft(find.text('Trip')).dy,
      lessThan(tester.getTopLeft(find.text('Work')).dy),
    );

    await tester.enterText(find.byType(TextField), 'tri');
    await tester.pump();
    expect(find.text('Trip'), findsOneWidget);
    expect(find.text('Work'), findsNothing);

    await tester.enterText(find.byType(TextField), 'nothing like it');
    await tester.pump();
    expect(find.text('No tags found'), findsOneWidget);
  });

  testWidgets('shows that there are no tags', (tester) async {
    server.tags = [];
    await pumpScreen(tester);

    expect(find.text('No tags yet'), findsOneWidget);
  });

  Future<void> chooseDeleteAll(WidgetTester tester) async {
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete all'));
    await tester.pumpAndSettle();
  }

  testWidgets('deletes all after saying how many and what becomes of the transactions',
      (tester) async {
    server.onWrite = (_) {
      server.tags = [];
      return http.Response('', 204);
    };
    await pumpScreen(tester);

    await chooseDeleteAll(tester);
    expect(dialogText('Delete all 2 tags?'), findsOneWidget);
    expect(dialogText('All transactions and securities stay, but lose their tags.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);
    expect(cachedTagIds(), '["trip"]');

    await chooseDeleteAll(tester);
    await confirmDeletion(tester);

    final request = server.writes.single;
    expect('${request.method} ${request.url.path}', 'DELETE /api/v1/tags/all');
    expect(request.url.queryParameters, {'count': '2'});
    expect(find.text('No tags yet'), findsOneWidget);
    expect(cachedTagIds(), '[]');
    expectPlainMessage(tester, 'All tags deleted');
  });

  testWidgets('asks again with the new number when the list has changed meanwhile',
      (tester) async {
    server.onWrite = (request) {
      final isOutdated = request.url.queryParameters['count'] != '${server.tags.length}';
      if (isOutdated) return _json({'error': 'count_changed', 'message': 'Changed'}, 409);
      server.tags = [];
      return http.Response('', 204);
    };
    await pumpScreen(tester);
    server.tags = [...server.tags, _tag('fun', 'Fun')];

    await chooseDeleteAll(tester);
    await confirmDeletion(tester);
    expect(dialogText('Delete all 3 tags?'), findsOneWidget);
    expect(cachedTagIds(), '["trip"]');
    expect(find.text('Fun'), findsOneWidget);

    await confirmDeletion(tester);
    expect(server.writes.map((request) => request.url.queryParameters['count']), ['2', '3']);
    expect(find.text('No tags yet'), findsOneWidget);
    expect(cachedTagIds(), '[]');
  });

  testWidgets('does not ask again when the changed list cannot be loaded', (tester) async {
    server.onWrite = (_) {
      server.onList = () => _json({'error': 'internal_server_error'}, 500);
      return _json({'error': 'count_changed', 'message': 'Changed'}, 409);
    };
    await pumpScreen(tester);

    await chooseDeleteAll(tester);
    await confirmDeletion(tester);

    expect(find.byType(AlertDialog), findsNothing);
    expectErrorMessage(tester, 'Could not load the tags');
  });

  testWidgets('a list kept from before a failed load cannot be deleted', (tester) async {
    await cache.replace([TransactionTag(id: 'trip', name: 'Trip')]);
    server.onList = () => _json({'error': 'internal_server_error'}, 500);
    await pumpScreen(tester);

    expect(find.text('Trip'), findsOneWidget);
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    expect(find.text('Delete all'), findsNothing);
  });

  testWidgets('a guest only sees the tags', (tester) async {
    server.tags = [for (final tag in server.tags) {...tag, 'can_edit': false}];
    await pumpScreen(tester);

    expect(find.text('Trip'), findsOneWidget);
    expect(find.byTooltip('More actions'), findsNothing);
    expect(find.byTooltip('New tag'), findsNothing);
    await tester.tap(find.text('Trip'));
    await tester.pumpAndSettle();
    expect(find.byType(TagFormScreen), findsNothing);
  });

  testWidgets('an older server says that it cannot delete all', (tester) async {
    server.onWrite = (_) => _json({'error': 'Tag not found'}, 404);
    await pumpScreen(tester);

    await chooseDeleteAll(tester);
    await confirmDeletion(tester);

    expectErrorMessage(tester, 'The server cannot delete all tags from the app yet');
    expect(find.text('Trip'), findsOneWidget);
    expect(cachedTagIds(), '["trip"]');
  });

  testWidgets('creates a tag', (tester) async {
    server.onWrite = (_) {
      final created = _tag('new', 'Garden', color: '#61c9ea');
      server.tags = [...server.tags, created];
      return _json(created, 201);
    };
    await pumpScreen(tester);

    await tester.tap(find.byTooltip('New tag'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Enter a name'), findsOneWidget);
    expect(server.writes, isEmpty);

    await tester.enterText(find.byType(TextFormField), ' Garden ');
    await tester.tap(find.byTooltip('#61c9ea'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(server.writes.single.method, 'POST');
    expect(jsonDecode(server.writes.single.body), {
      'tag': {'name': 'Garden', 'color': '#61c9ea'},
    });
    expect(find.byType(TagFormScreen), findsNothing);
    expect(find.text('Garden'), findsOneWidget);
  });

  testWidgets('losing the connection keeps the search and what is found', (tester) async {
    await pumpScreen(tester);
    await tester.enterText(find.byType(TextField), 'tri');
    await tester.pump();

    server.onList = () => throw http.ClientException('offline');
    await tester.fling(find.text('Trip'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(find.byType(PageNotice), findsOneWidget);
    expect(find.widgetWithText(TextField, 'tri'), findsOneWidget);
    expect(find.text('Trip'), findsOneWidget);
    expect(find.text('Work'), findsNothing);
  });

  testWidgets('changing a tag further down keeps the place in the list', (tester) async {
    server.tags = [
      for (var i = 10; i < 60; i++) _tag('$i', 'Tag $i'),
    ];
    server.onWrite = (_) {
      server.tags = [
        for (final tag in server.tags) tag['id'] == '55' ? _tag('55', 'Tag 55b') : tag,
      ];
      return _json(_tag('55', 'Tag 55b'));
    };
    await pumpScreen(tester);
    final list = find.byType(CustomScrollView);
    await tester.scrollUntilVisible(
      find.text('Tag 55'),
      400,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)).first,
    );
    await tester.pumpAndSettle();
    double offset() => tester
        .state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first)
        .position
        .pixels;
    final before = offset();
    expect(before, greaterThan(1000));

    await tester.tap(find.text('Tag 55'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Tag 55b');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Tag 55b'), findsOneWidget);
    expect(offset(), before);
  });

  testWidgets('renames a tag and keeps a color from outside the palette', (tester) async {
    server.tags = [_tag('trip', 'Trip', color: '#123456')];
    server.onWrite = (_) {
      server.tags = [_tag('trip', 'Journey', color: '#123456')];
      return _json(server.tags.single);
    };
    await pumpScreen(tester);

    await tester.tap(find.text('Trip'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('#123456'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Journey');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(server.writes.single.method, 'PATCH');
    expect(jsonDecode(server.writes.single.body), {
      'tag': {'name': 'Journey', 'color': '#123456'},
    });
    expect(find.text('Journey'), findsOneWidget);
    expect(database.rows['1']?['tag_names'], '["Journey"]');
  });

  testWidgets('saving twice sends one request', (tester) async {
    final answer = Completer<http.Response>();
    server.onWrite = (_) => answer.future;
    await pumpScreen(tester);
    await tester.tap(find.text('Trip'));
    await tester.pumpAndSettle();

    bool isLocked() => tester.widget<EditableText>(find.byType(EditableText).last).readOnly;
    expect(isLocked(), isFalse);
    await tester.tap(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    // What is typed now would be lost
    expect(isLocked(), isTrue);
    expect(spinnerIn<FilledButton>('Save'), findsOneWidget);
    answer.complete(_json(server.tags.last));
    await tester.pumpAndSettle();

    expect(server.writes, hasLength(1));
  });

  testWidgets('the form keeps the input when the server refuses it', (tester) async {
    server.onWrite = (_) => _json({'error': 'Name has already been taken'}, 422);
    await pumpScreen(tester);

    await tester.tap(find.text('Trip'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Work');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Name has already been taken'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Work'), findsOneWidget);
    expect(database.rows['1']?['tag_names'], '["Trip"]');
  });

  testWidgets('deletes without a replacement once confirmed', (tester) async {
    server.onWrite = (_) {
      server.remove('trip');
      return http.Response('', 204);
    };
    await pumpScreen(tester);

    await openDeletionOf(tester, 'Trip');
    expect(dialogText('Delete "Trip"?'), findsOneWidget);
    expect(dialogText('7 transactions'), findsOneWidget);
    await tester.tap(dialogText('Cancel'));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);

    await openDeletionOf(tester, 'Trip');
    await confirmDeletion(tester);

    expect(server.writes.single.method, 'DELETE');
    expect(server.writes.single.url.path, '/api/v1/tags/trip');
    expect(find.text('Trip'), findsNothing);
    expect(cachedTagIds(), '[]');
  });

  testWidgets('deletes with a replacement', (tester) async {
    server.onWrite = (_) {
      server.remove('trip');
      return http.Response('', 204);
    };
    await pumpScreen(tester);

    await openDeletionOf(tester, 'Trip');
    await chooseReplacement(tester, 'Work');
    await confirmDeletion(tester);

    expect(server.writes.single.url.path, '/api/v1/tags/trip/replacement');
    expect(jsonDecode(server.writes.single.body), {'replacement_tag_id': 'work'});
    expect(find.text('Trip'), findsNothing);
    expect(cachedTagIds(), '["work"]');
  });

  testWidgets('the only tag has no replacement to offer', (tester) async {
    server.tags = [_tag('trip', 'Trip')];
    await pumpScreen(tester);
    await openDeletionOf(tester, 'Trip');

    expect(find.text('Replace with'), findsNothing);
  });

  testWidgets('says so when the server cannot replace', (tester) async {
    server.onWrite = (_) => _json({'status': 404, 'error': 'Not Found'}, 404);
    await pumpScreen(tester);

    await openDeletionOf(tester, 'Trip');
    await chooseReplacement(tester, 'Work');
    await confirmDeletion(tester);

    expect(find.textContaining('cannot replace a tag from the app yet'), findsOneWidget);
    expect(find.text('Trip'), findsOneWidget);
    expect(cachedTagIds(), '["trip"]');
  });

  testWidgets('a deletion whose answer gets lost is shown', (tester) async {
    server.onWrite = (_) {
      server.remove('trip');
      throw http.ClientException('connection lost');
    };
    await pumpScreen(tester);
    await openDeletionOf(tester, 'Trip');
    await confirmDeletion(tester);

    expect(find.text('No connection to the server'), findsOneWidget);
    expect(find.text('Trip'), findsNothing);
    expect(cachedTagIds(), '[]');
  });

  testWidgets('publishes when the user left the screen during a deletion', (tester) async {
    final answer = Completer<http.Response>();
    server.onWrite = (_) => answer.future;
    await pumpScreen(tester);
    await openDeletionOf(tester, 'Trip');
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pump();

    await tester.pumpWidget(const SizedBox());
    server.remove('trip');
    answer.complete(http.Response('', 204));
    await tester.pumpAndSettle();

    expect(cachedTagIds(), '[]');
    expect(tester.takeException(), isNull);
  });

  group('leaving the form while it saves', () {
    // The screen below shows a running progress bar, which never settles
    const beforeTheFormIsGone = Duration(milliseconds: 50);
    const afterTheFormIsGone = Duration(seconds: 1);

    Future<Completer<http.Response>> saveAndGoBack(WidgetTester tester) async {
      final answer = Completer<http.Response>();
      server.onWrite = (_) => answer.future;
      await pumpScreen(tester);

      await tester.tap(find.text('Trip'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Journey');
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

        final renamed = _tag('trip', 'Journey');
        server.tags = [renamed];
        answer.complete(_json(renamed));
        await tester.pumpAndSettle();

        expect(find.byType(TagsScreen), findsOneWidget);
        expect(find.byType(TagFormScreen), findsNothing);
        expect(find.text('Journey'), findsOneWidget);
        expect(database.rows['1']?['tag_names'], '["Journey"]');
      });
    }

    testWidgets('still says when it failed', (tester) async {
      final answer = await saveAndGoBack(tester);
      await tester.pump(afterTheFormIsGone);

      answer.complete(_json({'error': 'Name has already been taken'}, 422));
      await tester.pumpAndSettle();

      expect(find.text('Name has already been taken'), findsOneWidget);
      expect(find.text('Trip'), findsOneWidget);
    });
  });

  testWidgets('says when a deletion failed after the user left', (tester) async {
    final answer = Completer<http.Response>();
    server.onWrite = (_) => answer.future;
    await pumpScreen(tester);
    await openDeletionOf(tester, 'Trip');
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await pumpAnimations(tester);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await leaveScreen(tester);
    answer.complete(_json({'error': 'Tag is in use'}, 422));
    await tester.pumpAndSettle();
    expect(find.text('Tag is in use'), findsOneWidget);
  });

  testWidgets('shows that a kept list is being loaded again', (tester) async {
    await pumpScreen(tester);
    await tester.pumpWidget(const SizedBox());

    final list = Completer<http.Response>();
    cache = TagCache();
    server.onList = () => list.future;
    await pumpScreen(tester, settles: false);
    expect(find.text('Trip'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    list.complete(_json(server.tags));
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('opens offline from the last loaded list with actions disabled', (tester) async {
    await pumpScreen(tester);
    await tester.pumpWidget(const SizedBox());

    cache = TagCache();
    server.onList = () => throw http.ClientException('offline');
    await pumpScreen(tester);

    expect(find.text('Offline, showing the last loaded list'), findsOneWidget);
    expect(find.text('Trip'), findsOneWidget);
    expect(find.byTooltip('New tag'), findsNothing);
    final delete = tester.widget<IconButton>(
      find.ancestor(of: find.byIcon(Icons.delete_outline), matching: find.byType(IconButton)).first,
    );
    expect(delete.onPressed, isNull);
  });

  testWidgets('offers a retry when nothing could be loaded', (tester) async {
    server.onList = () => _json({'error': 'Failed to fetch tags'}, 500);
    await pumpScreen(tester);
    expect(find.text('Could not load the tags'), findsWidgets);

    server.onList = null;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('Trip'), findsOneWidget);
  });

  testWidgets('asks to sign in again when the session ended', (tester) async {
    await pumpScreen(tester);
    token = null;
    await openDeletionOf(tester, 'Trip');
    await confirmDeletion(tester);

    expect(find.text('Session expired, sign in again'), findsOneWidget);
    expect(server.writes, isEmpty);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('a form tells above its button that the session ended', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('New tag'));
    await tester.pumpAndSettle();
    token = null;
    await tester.enterText(find.byType(TextFormField).first, 'Garden');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expectErrorInSaveBar(tester, 'Session expired, sign in again');
    expect(server.writes, isEmpty);
  });

  testWidgets('leaving a tag asks only when something was edited', (tester) async {
    final form = find.byType(TagFormScreen);
    await pumpScreen(tester);
    await tester.tap(find.text('Trip'));
    await tester.pumpAndSettle();
    await expectNoQuestionBeforeLeaving(tester, form);

    await tester.tap(find.text('Trip'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Journey');
    await tester.pump();
    await expectQuestionBeforeLeaving(tester, form);
  });
}
