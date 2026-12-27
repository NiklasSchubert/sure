import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/managed_merchant.dart';
import 'package:sure_mobile/fork/merchant_cache.dart';
import 'package:sure_mobile/fork/merchant_change_publisher.dart';
import 'package:sure_mobile/fork/merchant_edit_service.dart';
import 'package:sure_mobile/fork/merchant_form_screen.dart';
import 'package:sure_mobile/fork/merchant_rules_screen.dart';
import 'package:sure_mobile/fork/merchant_suggestion.dart';
import 'package:sure_mobile/fork/merchants_screen.dart';
import 'package:sure_mobile/fork/phone_files.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/merchant.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/transactions_provider.dart';
import 'package:sure_mobile/services/sync_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/category_fakes.dart';
import '../support/feedback.dart';
import '../support/merchant_fakes.dart';
import '../support/messages.dart';
import '../support/unsaved_edits.dart';
import 'support/account_entries_harness.dart' show CountingAuth;
import 'support/fake_phone_files.dart';

class _RecordingPublisher extends MerchantChangePublisher {
  final List<Map<String, String?>> published = [];

  _RecordingPublisher({required super.merchantsProvider, required super.cache})
      : super(transactionsProvider: FakeTransactionsProvider([]), database: FakeDatabase([]));

  @override
  Future<void> publish({
    required String accessToken,
    required List<ManagedMerchant> merchants,
    required MerchantReplacements replacements,
    bool asksServerForTransactions = false,
  }) {
    published.add(replacements.map((id, replacement) => MapEntry(id, replacement.merchant?.id)));
    return super.publish(
      accessToken: accessToken,
      merchants: merchants,
      replacements: replacements,
      asksServerForTransactions: asksServerForTransactions,
    );
  }
}

Map<String, dynamic> _merchant(String id, String name, {String? source, String? website}) => {
      'id': id,
      'name': name,
      'type': source == null ? 'FamilyMerchant' : 'ProviderMerchant',
      'color': source == null ? '#e99537' : null,
      'website_url': website,
      'logo_url': null,
      'source': source,
    };

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// Answers like the server, and lets a test answer the writes.
class _Server {
  List<Map<String, dynamic>> merchants = [
    _merchant('bakery', 'Bakery', website: 'bakery.example'),
    _merchant('zoo', 'Zoo'),
    _merchant('acme', 'Acme', source: 'enable_banking'),
  ];
  /// Null on a server that cannot suggest merges.
  List<Map<String, dynamic>>? suggestions;
  final List<http.Request> writes = [];
  FutureOr<http.Response> Function(http.Request) onWrite = (_) => http.Response('', 204);

  /// Answers instead of the list when set.
  FutureOr<http.Response> Function()? onList;

  void remove(String id) => merchants = merchants.where((m) => m['id'] != id).toList();

  late final client = MockClient((request) async {
    if (request.method != 'GET') {
      writes.add(request);
      return onWrite(request);
    }
    if (request.url.path.endsWith('/merchant_suggestions')) {
      final open = suggestions;
      if (open == null) return _json({'status': 404, 'error': 'Not Found'}, 404);
      return _json({
        'can_change': true,
        'total_count': open.length,
        'merchant_suggestions': open,
      });
    }
    if (request.url.path.endsWith('/transactions')) {
      return _json({
        'transactions': <Object>[],
        'pagination': {'total_count': 7},
      });
    }
    return onList?.call() ?? _json(merchants);
  });
}

void main() {
  late _Server server;
  late MerchantCache cache;
  late FakeMerchantsProvider merchantsProvider;
  late _RecordingPublisher publisher;
  late BankSyncController bankSync;
  late SurePullClock surePull;
  String? token;
  late FakePhoneFiles files;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    token = 'token';
    files = FakePhoneFiles();
    cache = MerchantCache();
    merchantsProvider = FakeMerchantsProvider([])
      ..merchants = server.merchants.map(Merchant.fromJson).toList();
    publisher = _RecordingPublisher(merchantsProvider: merchantsProvider, cache: cache);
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
          ChangeNotifierProvider.value(value: bankSync),
          ChangeNotifierProvider.value(value: surePull),
          ChangeNotifierProvider<AuthProvider>(create: (_) => CountingAuth()),
          ChangeNotifierProvider<TransactionsProvider>(
            create: (_) => FakeTransactionsProvider([]),
          ),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MerchantsScreen(
            service: MerchantEditService(client: client ?? server.client),
            suggestionService: MerchantSuggestionService(client: client ?? server.client),
            cache: cache,
            publisher: publisher,
            accessTokenLoader: () async => token,
            files: files,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder rowButton(String name, String tooltip) => find.descendant(
        of: find.ancestor(of: find.text(name), matching: find.byType(ListTile)),
        matching: find.byTooltip(tooltip),
      );

  Finder dialogText(String text) =>
      find.descendant(of: find.byType(AlertDialog), matching: find.textContaining(text));

  Finder nameField() => find.byType(TextFormField).first;
  Finder websiteField() => find.byType(TextFormField).last;

  Future<void> openForm(WidgetTester tester, String name) async {
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  Future<void> deleteBakery(WidgetTester tester) async {
    await tester.tap(rowButton('Bakery', 'Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
  }

  testWidgets('lists own merchants before those from providers, and searches', (tester) async {
    await pumpScreen(tester);

    final tops = [
      for (final text in ['Your merchants', 'Bakery', 'Zoo', 'Provider merchants', 'Acme'])
        tester.getTopLeft(find.text(text)).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(find.text('Enable Banking'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'bak');
    await tester.pump();
    expect(find.text('Bakery'), findsOneWidget);
    expect(find.text('Zoo'), findsNothing);
    expect(find.text('Provider merchants'), findsNothing);

    await tester.enterText(find.byType(TextField), 'nothing like it');
    await tester.pump();
    expect(find.text('No merchants found'), findsOneWidget);
  });

  group('the logo', () {
    late Directory folder;
    const logoPath = '/api/v1/merchants/bakery/logo';

    setUp(() {
      folder = Directory.systemTemp.createTempSync('picked');
      final file = File('${folder.path}/picked')..writeAsStringSync('picture');
      files.picked = PickedFile(file: file, name: 'Logo.PNG', size: 7);
      server.merchants = [
        {..._merchant('bakery', 'Bakery'), 'has_uploaded_logo': true},
        _merchant('acme', 'Acme', source: 'plaid'),
      ];
      server.onWrite = (_) => _json(_merchant('bakery', 'Bakery'));
    });

    tearDown(() => folder.deleteSync(recursive: true));

    Future<void> chooseLogo(WidgetTester tester) async {
      await tester.tap(find.text('Choose logo'));
      await tester.pumpAndSettle();
    }

    // Reading the picked file runs outside the test's clock
    Future<void> saveUpload(WidgetTester tester) async {
      await tester.runAsync(() async {
        await tester.tap(find.text('Save'));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
    }

    testWidgets('is uploaded with Save, alone when nothing else changed', (tester) async {
      await pumpScreen(tester);
      await openForm(tester, 'Bakery');
      await chooseLogo(tester);
      expect(server.writes, isEmpty);
      await saveUpload(tester);

      final upload = server.writes.single;
      expect((upload.method, upload.url.path), ('POST', logoPath));
      expect(upload.body, allOf(contains('content-type: image/png'), contains('picture')));
      expect(find.byType(MerchantFormScreen), findsNothing);
      expect(files.calls, ['pick up to 5242880', 'delete ${files.picked!.file.path}']);
    });

    testWidgets('goes to the new merchant, which stays when the upload fails', (tester) async {
      server.onWrite = (request) => request.url.path.endsWith('/logo')
          ? _json({'error': 'unprocessable_entity', 'message': 'Logo is broken'}, 422)
          : _json(_merchant('new', 'Florist'), 201);
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('New merchant'));
      await tester.pumpAndSettle();
      await tester.enterText(nameField(), 'Florist');
      await chooseLogo(tester);
      await saveUpload(tester);

      expect([for (final write in server.writes) write.url.path], [
        '/api/v1/merchants',
        '/api/v1/merchants/new/logo',
      ]);
      expect(find.byType(MerchantFormScreen), findsNothing);
      expect(find.textContaining('saved, but not its logo. Logo is broken'), findsOneWidget);
    });

    testWidgets('is removed with Save, unless undone', (tester) async {
      await pumpScreen(tester);
      await openForm(tester, 'Bakery');
      await tester.tap(find.text('Remove logo'));
      await tester.pumpAndSettle();
      expect(find.text('Remove logo'), findsNothing);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      await save(tester);
      expect(server.writes, isEmpty);

      await openForm(tester, 'Bakery');
      await tester.tap(find.text('Remove logo'));
      await tester.pumpAndSettle();
      await save(tester);
      expect((server.writes.single.method, server.writes.single.url.path), ('DELETE', logoPath));
    });

    testWidgets('tells when the server is too old for it', (tester) async {
      server.onWrite = (_) => _json({'status': 404, 'error': 'Not Found'}, 404);
      await pumpScreen(tester);
      await openForm(tester, 'Bakery');
      await tester.tap(find.text('Remove logo'));
      await tester.pumpAndSettle();
      await save(tester);

      expect(find.text('Your server cannot change logos from the app yet'), findsOneWidget);
    });

    testWidgets('must be a picture the phone can hand over', (tester) async {
      await pumpScreen(tester);
      await openForm(tester, 'Bakery');
      files.picked = pickedFile('logo.svg');
      await chooseLogo(tester);
      expect(find.text('Choose a JPEG, PNG or WebP image'), findsOneWidget);
      expect(files.calls.last, 'delete /cache/picked');

      files.failure = const PhoneFilesException(PhoneFilesFailure.tooLarge);
      await chooseLogo(tester);
      expect(find.text('The file is too large. The limit is 5 MB.'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('cannot be changed for a merchant from a provider', (tester) async {
      await pumpScreen(tester);
      await openForm(tester, 'Acme');
      expect(find.text('Edit merchant'), findsOneWidget);
      expect(find.text('Choose logo'), findsNothing);
    });

    testWidgets('that was chosen is an unsaved edit, and deleted when discarded', (tester) async {
      await pumpScreen(tester);
      await openForm(tester, 'Bakery');
      await chooseLogo(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      expect(find.byType(MerchantFormScreen), findsNothing);
      expect(files.calls.last, startsWith('delete '));
      expect(server.writes, isEmpty);
    });
  });

  testWidgets('leads to the rules, and shows afterwards what they changed', (tester) async {
    await pumpScreen(tester);
    final openRules = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.rule));
    expect(openRules.tooltip, 'Merge automatically');
    await http.runWithClient(() async {
      openRules.onPressed?.call();
      await tester.pumpAndSettle();
    }, () => MockClient((_) async => _json({'status': 404, 'error': 'Not Found'}, 404)));
    expect(find.text('The server cannot merge merchants automatically yet'), findsOneWidget);
    expect(find.byType(MerchantRulesScreen), findsOneWidget);

    server.remove('acme');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Acme'), findsNothing);
  });

  testWidgets('creates a merchant', (tester) async {
    final created = _merchant('new', 'Florist');
    server.onWrite = (_) {
      server.merchants = [...server.merchants, created];
      return _json(created, 201);
    };
    await pumpScreen(tester);

    await tester.tap(find.byTooltip('New merchant'));
    await tester.pumpAndSettle();
    await save(tester);
    expect(find.text('Enter a name'), findsOneWidget);
    expect(server.writes, isEmpty);

    await tester.enterText(nameField(), ' Florist ');
    await tester.enterText(websiteField(), ' florist.example ');
    await tester.tap(find.byTooltip('#61c9ea'));
    await save(tester);

    expect(server.writes.single.method, 'POST');
    expect(jsonDecode(server.writes.single.body), {
      'merchant': {'name': 'Florist', 'color': '#61c9ea', 'website_url': 'florist.example'},
    });
    expect(find.byType(MerchantFormScreen), findsNothing);
    expect(find.text('Florist'), findsOneWidget);
    expect(publisher.published, [
      {'new': 'new'},
    ]);
  });

  testWidgets('edits a merchant of the family', (tester) async {
    server.onWrite = (_) {
      server.remove('bakery');
      server.merchants = [...server.merchants, _merchant('bakery', 'Corner Bakery')];
      return _json(_merchant('bakery', 'Corner Bakery'));
    };
    await pumpScreen(tester);

    await openForm(tester, 'Bakery');
    expect(find.widgetWithText(TextFormField, 'bakery.example'), findsOneWidget);
    expect(find.textContaining('your own copy'), findsNothing);
    await tester.enterText(nameField(), 'Corner Bakery');
    await tester.enterText(websiteField(), '');
    await save(tester);

    expect(server.writes.single.method, 'PATCH');
    expect(jsonDecode(server.writes.single.body), {
      'merchant': {'name': 'Corner Bakery', 'website_url': ''},
    });
    expect(publisher.published, [
      {'bakery': 'bakery'},
    ]);
  });

  testWidgets('a provider merchant is replaced by the copy of the family', (tester) async {
    server.onWrite = (_) {
      server.remove('acme');
      server.merchants = [...server.merchants, _merchant('copy', 'Our Acme')];
      return _json(_merchant('copy', 'Our Acme'));
    };
    await pumpScreen(tester);

    await openForm(tester, 'Acme');
    expect(find.textContaining('your own copy'), findsOneWidget);
    await tester.enterText(nameField(), 'Our Acme');
    await save(tester);

    // A website sent along would replace that of a merchant with this name
    expect(jsonDecode(server.writes.single.body), {
      'merchant': {'name': 'Our Acme'},
    });
    expect(find.text('Acme'), findsNothing);
    expect(find.text('Our Acme'), findsOneWidget);
    expect(publisher.published, [
      {'acme': 'copy'},
    ]);
  });

  testWidgets('the form keeps the input when the server refuses it', (tester) async {
    server.onWrite = (_) => _json({
          'error': 'unprocessable_entity',
          'message': 'Name has already been taken',
          'errors': ['Name has already been taken'],
        }, 422);
    await pumpScreen(tester);

    await openForm(tester, 'Zoo');
    await tester.enterText(nameField(), 'Bakery');
    await save(tester);

    expect(find.text('Name has already been taken'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Bakery'), findsOneWidget);
    expect(publisher.published, isEmpty);
  });

  testWidgets('saving twice in a row sends one request', (tester) async {
    final answer = Completer<http.Response>();
    server.onWrite = (_) => answer.future;
    await pumpScreen(tester);
    await openForm(tester, 'Zoo');
    await tester.enterText(nameField(), 'Animal Park');

    final onPressed = tester.widget<FilledButton>(find.byType(FilledButton)).onPressed!;
    onPressed();
    onPressed();
    await tester.pump();
    expect(spinnerIn<FilledButton>('Save'), findsOneWidget);
    answer.complete(_json(_merchant('zoo', 'Zoo')));
    await tester.pumpAndSettle();

    expect(server.writes, hasLength(1));
  });

  testWidgets('deletes after saying what happens', (tester) async {
    server.onWrite = (_) {
      server.remove('bakery');
      return http.Response('', 204);
    };
    await pumpScreen(tester);

    await tester.tap(rowButton('Bakery', 'Delete'));
    await tester.pumpAndSettle();
    expect(dialogText('Delete "Bakery"?'), findsOneWidget);
    expect(dialogText('7 transactions'), findsOneWidget);
    expect(dialogText('bills and recurring transactions are deleted'), findsOneWidget);
    await tester.tap(dialogText('Cancel'));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);

    await deleteBakery(tester);
    expect(server.writes.single.method, 'DELETE');
    expect(server.writes.single.url.path, '/api/v1/merchants/bakery');
    expect(find.text('Bakery'), findsNothing);
    expect(publisher.published, [
      {'bakery': null},
    ]);
  });

  testWidgets('removing a provider merchant says that it is not deleted', (tester) async {
    await pumpScreen(tester);

    await tester.tap(rowButton('Acme', 'Remove'));
    await tester.pumpAndSettle();
    expect(dialogText('Remove "Acme"?'), findsOneWidget);
    expect(dialogText('The merchant itself is not deleted'), findsOneWidget);
    expect(dialogText('bills'), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(server.writes.single.url.path, '/api/v1/merchants/acme');
  });

  testWidgets('merges the selected merchants after naming them', (tester) async {
    server.onWrite = (_) {
      server.remove('bakery');
      server.remove('acme');
      return _json(_merchant('zoo', 'Zoo'));
    };
    await pumpScreen(tester);

    await tester.tap(find.byTooltip('Merge merchants'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Choose target')).onPressed,
      isNull,
    );

    await tester.tap(find.text('Bakery'));
    await tester.tap(find.text('Acme'));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.text('Choose target'));
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    expect(find.descendant(of: sheet, matching: find.text('Which merchant stays?')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('Bakery')), findsNothing);
    await tester.tap(find.descendant(of: sheet, matching: find.text('Zoo')));
    await tester.pumpAndSettle();

    expect(dialogText('Merge into "Zoo"?'), findsOneWidget);
    expect(dialogText('• Bakery'), findsOneWidget);
    expect(dialogText('• Acme'), findsOneWidget);
    expect(dialogText('takes over the transactions, bills and rules'), findsOneWidget);
    expect(dialogText('Your own merchants among them are deleted'), findsOneWidget);
    expect(server.writes, isEmpty);
    await tester.tap(find.widgetWithText(TextButton, 'Merge'));
    await tester.pumpAndSettle();

    expect(server.writes.single.url.path, '/api/v1/merchants/merge');
    expect(jsonDecode(server.writes.single.body), {
      'target_id': 'zoo',
      'source_ids': ['acme', 'bakery'],
    });
    expect(publisher.published, [
      {'acme': 'zoo', 'bakery': 'zoo'},
    ]);
    expect(find.text('Choose target'), findsNothing);
  });

  testWidgets('a merge that two bills prevent says which', (tester) async {
    const message = 'Nothing was merged: "Zoo" and "Bakery" both have the bill "Streaming".';
    server.onWrite = (_) => _json({
          'error': 'recurring_series_conflict',
          'message': message,
          'errors': [message],
        }, 422);
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('Merge merchants'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bakery'));
    await tester.pump();
    await tester.tap(find.text('Choose target'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('Zoo')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Merge'));
    await tester.pumpAndSettle();

    expect(find.text(message), findsOneWidget);
    expect(find.text('Bakery'), findsOneWidget);
    expect(publisher.published, isEmpty);
  });

  testWidgets('saving without a change sends nothing', (tester) async {
    await pumpScreen(tester);
    await openForm(tester, 'Acme');
    await save(tester);

    expect(find.byType(MerchantFormScreen), findsNothing);
    expect(server.writes, isEmpty);
    expect(publisher.published, isEmpty);
  });

  testWidgets('merging everything leaves no target', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('Merge merchants'));
    await tester.pumpAndSettle();
    for (final name in ['Bakery', 'Zoo', 'Acme']) {
      await tester.tap(find.text(name));
    }
    await tester.pump();
    await tester.tap(find.text('Choose target'));
    await tester.pumpAndSettle();

    expect(find.text('Leave at least one merchant unselected as the target'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
  });

  group('on a server without the endpoints', () {
    const unsupported = 'The server cannot change merchants from the app yet';

    testWidgets('a deletion says so', (tester) async {
      server.onWrite = (_) => _json({'status': 404, 'error': 'Not Found'}, 404);
      await pumpScreen(tester);
      await deleteBakery(tester);

      expect(find.text(unsupported), findsOneWidget);
      expect(find.text('Bakery'), findsOneWidget);
      expect(publisher.published, isEmpty);
    });

    testWidgets('a new merchant says so instead of asking for a file', (tester) async {
      server.onWrite =
          (_) => _json({'error': 'missing_file', 'message': 'Please provide a CSV file.'}, 422);
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('New merchant'));
      await tester.pumpAndSettle();
      await tester.enterText(nameField(), 'Florist');
      await save(tester);

      expect(find.text(unsupported), findsOneWidget);
    });
  });

  testWidgets('a merchant deleted elsewhere leaves the list', (tester) async {
    await pumpScreen(tester);
    server.remove('bakery');
    server.onWrite = (_) => _json({'error': 'not_found', 'message': 'Merchant not found'}, 404);
    await deleteBakery(tester);

    expect(find.text('This merchant no longer exists'), findsOneWidget);
    expect(find.text('Bakery'), findsNothing);
  });

  testWidgets('opens offline from the last loaded list with actions disabled', (tester) async {
    await pumpScreen(tester);
    await tester.pumpWidget(const SizedBox());

    await pumpScreen(tester, MockClient((_) async => throw http.ClientException('offline')));

    expect(find.text('Offline, showing the last loaded list'), findsOneWidget);
    expect(find.text('Bakery'), findsOneWidget);
    expect(find.byTooltip('New merchant'), findsNothing);
    final delete = tester.widget<IconButton>(
      find.ancestor(of: find.byIcon(Icons.delete_outline), matching: find.byType(IconButton)).first,
    );
    expect(delete.onPressed, isNull);
  });

  testWidgets('offers a retry when nothing could be loaded', (tester) async {
    server.onList = () => _json({'error': 'internal_server_error'}, 500);
    await pumpScreen(tester);
    expect(find.text('Could not load the merchants'), findsWidgets);

    server.onList = null;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();

    expect(find.text('Bakery'), findsOneWidget);
  });

  testWidgets('shows that there are no merchants', (tester) async {
    server.merchants = [];
    await pumpScreen(tester);

    expect(find.text('No merchants found'), findsOneWidget);
  });

  testWidgets('a form tells above its button that the session ended', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('New merchant'));
    await tester.pumpAndSettle();
    token = null;
    await tester.enterText(find.byType(TextFormField).first, 'Garden');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expectErrorInSaveBar(tester, 'Session expired, sign in again');
    expect(server.writes, isEmpty);
  });

  testWidgets('a session that expired meanwhile changes nothing', (tester) async {
    await pumpScreen(tester);
    token = null;
    await deleteBakery(tester);

    expect(server.writes, isEmpty);
    expect(find.text('Session expired, sign in again'), findsOneWidget);
    expect(find.byTooltip('New merchant'), findsOneWidget);
  });

  group('leaving the form while it saves', () {
    // The screen below shows a running progress bar, which never settles
    const beforeTheFormIsGone = Duration(milliseconds: 50);
    const afterTheFormIsGone = Duration(seconds: 1);

    Future<Completer<http.Response>> saveAndGoBack(WidgetTester tester) async {
      final answer = Completer<http.Response>();
      server.onWrite = (_) => answer.future;
      await pumpScreen(tester);
      await openForm(tester, 'Zoo');
      await tester.enterText(nameField(), 'Animal Park');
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

        final renamed = _merchant('zoo', 'Animal Park');
        server.remove('zoo');
        server.merchants = [...server.merchants, renamed];
        answer.complete(_json(renamed));
        await tester.pumpAndSettle();

        expect(find.byType(MerchantFormScreen), findsNothing);
        expect(find.byType(MerchantsScreen), findsOneWidget);
        expect(find.text('Animal Park'), findsOneWidget);
        expect(publisher.published, [
          {'zoo': 'zoo'},
        ]);
      });
    }

    testWidgets('still says when it failed', (tester) async {
      final answer = await saveAndGoBack(tester);
      await tester.pump(afterTheFormIsGone);

      answer.complete(_json({'error': 'unprocessable_entity', 'message': 'Name taken'}, 422));
      await tester.pumpAndSettle();

      expect(find.text('Name taken'), findsOneWidget);
      expect(find.byType(MerchantsScreen), findsOneWidget);
      expect(publisher.published, isEmpty);
    });
  });

  testWidgets('shows a running deletion, and its failure after the user left', (tester) async {
    final answer = Completer<http.Response>();
    server.onWrite = (_) => answer.future;
    await pumpScreen(tester);
    await tester.tap(rowButton('Bakery', 'Delete'));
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
    await tester.tap(rowButton('Bakery', 'Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pump();

    await tester.pumpWidget(const SizedBox());
    server.remove('bakery');
    answer.complete(http.Response('', 204));
    await tester.pumpAndSettle();

    expect(publisher.published, [
      {'bakery': null},
    ]);
    expect(tester.takeException(), isNull);
  });

  group('when the answer gets lost', () {
    testWidgets('a deletion that happened is published', (tester) async {
      server.onWrite = (_) {
        server.remove('bakery');
        throw http.ClientException('connection lost');
      };
      await pumpScreen(tester);
      await deleteBakery(tester);

      expect(find.text('Bakery'), findsNothing);
      expect(publisher.published, [
        {'bakery': null},
      ]);
    });

    testWidgets('a deletion that did not happen is not', (tester) async {
      server.onWrite = (_) => throw http.ClientException('connection lost');
      await pumpScreen(tester);
      await deleteBakery(tester);

      expect(find.text('Bakery'), findsOneWidget);
      expect(publisher.published, isEmpty);
    });

    testWidgets('the copy of a provider merchant is found', (tester) async {
      server.onWrite = (_) {
        server.remove('acme');
        server.merchants = [...server.merchants, _merchant('copy', 'Our Acme')];
        throw http.ClientException('connection lost');
      };
      await pumpScreen(tester);
      await openForm(tester, 'Acme');
      await tester.enterText(nameField(), 'Our Acme');
      await save(tester);

      expect(find.text('No connection to the server'), findsOneWidget);
      expect(publisher.published, [
        {'acme': 'copy'},
      ]);
    });

    testWidgets('a new merchant reaches the other screens', (tester) async {
      server.onWrite = (_) {
        server.merchants = [...server.merchants, _merchant('new', 'Florist')];
        throw http.ClientException('connection lost');
      };
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('New merchant'));
      await tester.pumpAndSettle();
      await tester.enterText(nameField(), 'Florist');
      await save(tester);

      expect(merchantsProvider.calls, contains('fetch merchants'));
      expect(cache.find('new'), isNotNull);
    });
  });

  testWidgets('a deletion is published although the list never arrives', (tester) async {
    server.onWrite = (_) {
      server.onList = () => Completer<http.Response>().future;
      return http.Response('', 204);
    };
    await pumpScreen(tester);
    await deleteBakery(tester);

    expect(find.text('Bakery'), findsNothing);
    expect(cache.find('bakery'), isNull);
    expect(publisher.published, [
      {'bakery': null},
    ]);
    expect(merchantsProvider.calls, contains('clear merchants'));
    // The next change need not wait for it either
    expect(find.byTooltip('New merchant'), findsOneWidget);

    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('a failed reload after a deletion does not bring the merchant back', (tester) async {
    server.onWrite = (_) {
      server.onList = () => _json({'error': 'internal_server_error'}, 500);
      return http.Response('', 204);
    };
    await pumpScreen(tester);
    await deleteBakery(tester);

    expect(find.text('Bakery'), findsNothing);
    expect(cache.merchants.map((m) => m.id), ['zoo', 'acme']);
  });

  testWidgets('a list requested before a deletion does not bring the merchant back',
      (tester) async {
    await pumpScreen(tester);
    final outdated = _json(server.merchants);
    final slowList = Completer<http.Response>();
    server.onList = () => slowList.future;
    await tester.fling(find.text('Bakery'), const Offset(0, 400), 1000);
    await tester.pump(const Duration(seconds: 1));

    server.onWrite = (_) {
      server.remove('bakery');
      server.onList = null;
      return http.Response('', 204);
    };
    await tester.tap(rowButton('Bakery', 'Delete'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pump(const Duration(seconds: 1));
    slowList.complete(outdated);
    await tester.pumpAndSettle();

    expect(find.text('Bakery'), findsNothing);
    expect(cache.merchants.map((m) => m.id), ['zoo', 'acme']);
    expect(publisher.published, hasLength(1));
  });

  testWidgets('leaving a merchant asks only when something was edited', (tester) async {
    final form = find.byType(MerchantFormScreen);
    await pumpScreen(tester);
    await openForm(tester, 'Zoo');
    await expectNoQuestionBeforeLeaving(tester, form);

    await openForm(tester, 'Zoo');
    await tester.enterText(nameField(), 'Animal Park');
    await tester.pump();
    await expectQuestionBeforeLeaving(tester, form);
  });

  group('suggestions', () {
    Map<String, dynamic> suggest(int merchant, int target, {String? brand}) => {
          'brand': brand,
          'transactions_count': 3,
          'merchant': server.merchants[merchant],
          'target': server.merchants[target],
        };

    Future<void> openSuggestions(WidgetTester tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('Same merchant?'));
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    testWidgets('are counted on the list, and only when there are any', (tester) async {
      server.suggestions = [suggest(2, 0), suggest(1, 0)];
      await pumpScreen(tester);
      expect(find.text('2 questions'), findsOneWidget);

      for (final none in [<Map<String, dynamic>>[], null]) {
        server.suggestions = none;
        await tester.pumpWidget(const SizedBox());
        await pumpScreen(tester);
        expect(find.text('Same merchant?'), findsNothing);
        expect(find.text('Bakery'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
      }
    });

    testWidgets('merge a bank merchant at once', (tester) async {
      server.suggestions = [suggest(2, 0, brand: 'Bakery')];
      server.onWrite = (_) {
        final target = server.merchants.first;
        server
          ..suggestions = []
          ..remove('acme');
        return _json(target);
      };
      await openSuggestions(tester);
      expect(find.text('Probably Bakery. Merge?'), findsOneWidget);
      expect(find.text('3 transactions'), findsOneWidget);
      expect(find.textContaining('cannot be undone'), findsOneWidget);
      await tap(tester, 'Merge');

      final request = server.writes.single;
      expect(request.url.path, '/api/v1/merchant_suggestions/merge');
      expect(jsonDecode(request.body), {
        'merchant_id': 'acme',
        'suggested_id': 'bakery',
        'target_id': 'bakery',
      });
      expect(publisher.published, contains(equals({'acme': 'bakery'})));
      expect(find.text('Merchants merged'), findsOneWidget);
      expect(find.text('No open questions'), findsOneWidget);
    });

    testWidgets('ask first when merging deletes a merchant of the user', (tester) async {
      server.suggestions = [suggest(1, 0)];
      await openSuggestions(tester);
      expect(find.text('Looks like Bakery. Merge?'), findsOneWidget);

      await tap(tester, 'Merge');
      expect(dialogText('Your own merchants among them are deleted.'), findsOneWidget);
      await tap(tester, 'Cancel');
      expect(server.writes, isEmpty);
      expect(find.text('Looks like Bakery. Merge?'), findsOneWidget);
    });

    testWidgets('can be merged into another merchant', (tester) async {
      server.suggestions = [suggest(2, 0)];
      server.onWrite = (_) => _json(server.merchants[1]);
      await openSuggestions(tester);
      await tap(tester, 'Choose another');
      await tap(tester, 'Zoo');
      await tap(tester, 'Merge');

      expect(jsonDecode(server.writes.single.body), {
        'merchant_id': 'acme',
        'suggested_id': 'bakery',
        'target_id': 'zoo',
      });
      expect(publisher.published, contains(equals({'acme': 'zoo'})));
    });

    testWidgets('can be declined', (tester) async {
      server.suggestions = [suggest(2, 0)];
      server.onWrite = (_) {
        server.suggestions = [];
        return http.Response('', 204);
      };
      await openSuggestions(tester);
      await tap(tester, 'Not the same');

      expect(server.writes.single.url.path, '/api/v1/merchant_suggestions/reject');
      expect(find.text('Got it, you will not be asked again'), findsOneWidget);
      expect(find.text('No open questions'), findsOneWidget);
      expect(publisher.published, isEmpty);
    });

    testWidgets('stay open when the answer is refused', (tester) async {
      server.suggestions = [suggest(2, 0)];
      server.onWrite = (_) => _json({
            'error': 'recurring_series_conflict',
            'message': 'Both have the same bill',
          }, 422);
      await openSuggestions(tester);
      await tap(tester, 'Merge');

      expect(find.text('Both have the same bill'), findsOneWidget);
      expect(find.text('Looks like Bakery. Merge?'), findsOneWidget);
      expect(publisher.published, isEmpty);
    });
  });
}
