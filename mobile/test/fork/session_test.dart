import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_settings_store.dart';
import 'package:sure_mobile/fork/bills_cache.dart';
import 'package:sure_mobile/fork/category_cache.dart';
import 'package:sure_mobile/fork/insights_feed.dart';
import 'package:sure_mobile/fork/insights_service.dart';
import 'package:sure_mobile/fork/managed_merchant.dart';
import 'package:sure_mobile/fork/merchant_cache.dart';
import 'package:sure_mobile/fork/merchant_logo_files.dart';
import 'package:sure_mobile/fork/phone_files.dart';
import 'package:sure_mobile/fork/recurring_cache.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/tag_cache.dart';
import 'package:sure_mobile/fork/transaction_cache_prune.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/fork/unanswered_transfer_store.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/models/transaction_tag.dart';
import 'package:sure_mobile/models/user.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/services/sync_service.dart';

import '../support/fake_sqflite.dart';
import '../support/insight_fixtures.dart';
import '../support/transaction_edit_fixtures.dart';
import 'support/account_settings_server.dart' show AccountSettingsServer;

const _filesWithStorageOfTheirOwn = {
  'session.dart',
  // Survives on purpose, readable for its user only
  'unanswered_transfer_store.dart',
  // Holds only when a refresh began, for both isolates
  'background_access_token.dart',
  // Holds nothing of the user, and the background isolate has no session
  'budget_widget_background.dart',
};

/// Long-lived state that holds nothing of the user.
const _harmlessState = {
  // Only tests set it
  'app_language.dart': {'debugAppLocale'},
  'budget_widget_refresh.dart': {'_hasHomeWidgets', '_latestRefresh'},
  'budget_widget_scope.dart': {'_hasWidgets'},
  // Counts changes
  'category_change_publisher.dart': {'categoryRevision'},
  'transaction_cache_prune.dart': {'_changeCount'},
  // Emptied when each retry ends
  'failed_upload.dart': {'_localIdsAtWork'},
  // What ships with the app
  'brand_logo.dart': {'_loaded', '_loading'},
  'merchant_logo.dart': {'_sharedClient', 'clock'},
  'session.dart': {'_current', '_changes', '_cleaning', 'lastShown'},
  'account_statement.dart': {'contentTypes'},
};

/// What they write, and where it is deleted.
const _filesThatWriteElsewhere = {
  // PhoneFiles.deleteAll
  'fork_api_client.dart': 'exports',
  // Session._deleteStored
  'merchant_logo_files.dart': 'logos',
  // showBudgetWidgetsLoggedOut
  'budget_widget_refresh.dart': 'the snapshot of the widgets',
};

/// Variables outside a function or instance, by how the formatter writes them.
Set<String> _longLivedVariables(String source) {
  final other = RegExp(
    r'^(?:const|import|export|part|library|typedef|class|abstract|sealed|base|interface|mixin|'
    r'enum|extension|external|final class)\b|^[@/})\s]|\bget \w+',
  );
  final immutable = RegExp(r'= (?:RegExp|DateTime)\(');
  final functionTypes = RegExp(r'\bFunction\([^)]*\)');
  final recordType = RegExp(r'^\([^)]*\)');
  final variable = RegExp(r'^[^=(;]*?\b(\w+)(?: =(?!>)|;)');
  return {
    for (final line in source.split('\n'))
      if (line.replaceFirst(RegExp('^  static '), '') case final declaration
          when !other.hasMatch(declaration) && !immutable.hasMatch(declaration))
        if (variable.firstMatch(
          declaration.replaceAll(functionTypes, 'Function').replaceFirst(recordType, 'Record'),
        ) case final match?)
          match[1]!,
    if (source.contains('Expando<')) 'Expando',
  };
}

/// They belong to the phone and outlast every session.
const _deviceSettings = {
  'theme_mode': 'dark',
  'accent': 'red',
  'uses_system_colors': false,
  'guides_new_transactions': false,
};

/// They work for a session rather than keep something of it.
const _keptServices = {
  'AccountRecalculations',
  'LinkedPaymentPublisher',
  'ImportFollower',
  'PendingUploads',
};

Iterable<File> _forkFiles() => Directory('lib/fork')
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith('.dart'));

User _user(String id) => User(id: id, email: '$id@example.com', firstName: '', lastName: '', uiLayout: 'dashboard', aiEnabled: false);

void _signIn(String id, {bool isResumed = false}) => Session.follow(
      user: _user(id),
      tokens: null,
      apiKey: 'key',
      isResumed: isResumed,
    );

Future<void> _untilReady() async {
  while (!Session.current.isReady) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<Set<String>> _storedKeys() async => (await SharedPreferences.getInstance()).getKeys();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final fileCalls = <String>[];

  setUp(() {
    SharedPreferences.setMockInitialValues(_deviceSettings);
    FlutterSecureStorage.setMockInitialValues({});
    FakeSqflite.install();
    Session.reset();
    fileCalls.clear();
    messenger.setMockMethodCallHandler(PhoneFiles.channel, (call) async {
      fileCalls.add(call.method);
      return null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(PhoneFiles.channel, null));

  Future<void> fillCaches() async {
    await BillsCache().save([{'id': 'rent'}]);
    await RecurringCache().save([{'id': 'gym'}]);
    await CategoryCache.instance.replace([models.Category(id: 'food', name: 'Food')]);
    await TagCache.instance.replace([TransactionTag(id: 'trip', name: 'Trip')]);
    await MerchantCache.instance.replace([const ManagedMerchant(id: 'shop', name: 'Shop')]);
    TransactionMetaStore.instance.record({'id': 'tx', 'excluded': true});
    rememberMerge(removedId: 'gone', survivor: null);
    final settings = AccountSettingsServer();
    await Session.current.keep<AccountSettingsStore>(() => settings.store).load('token');
    await pumpEventQueue();
  }

  Future<void> expectNothingKept() async {
    expect(await BillsCache().load(), isNull);
    expect(await RecurringCache().load(), isNull);
    await CategoryCache.instance.load();
    expect(CategoryCache.instance.categories, isEmpty);
    await TagCache.instance.load();
    expect(TagCache.instance.tags, isEmpty);
    await MerchantCache.instance.load();
    expect(MerchantCache.instance.merchants, isEmpty);
    await TransactionMetaStore.instance.load();
    expect(TransactionMetaStore.instance.get('tx').excluded, isFalse);
    expect(wasRemovedHere('gone'), isFalse);
    await AccountSettingsStore.instance.open();
    expect(AccountSettingsStore.instance.user, isNull);
  }

  group('every fork cache takes part:', () {
    test('none has storage of its own', () {
      final others = [
        for (final file in _forkFiles())
          if (file.readAsStringSync().contains('SharedPreferences') &&
              !_filesWithStorageOfTheirOwn.contains(file.uri.pathSegments.last))
            file.path,
      ];

      expect(others, isEmpty, reason: 'Use Session.read and Session.write');
    });

    test('none keeps state outside the session', () {
      final found = <String, Set<String>>{};
      for (final file in _forkFiles()) {
        final names = _longLivedVariables(file.readAsStringSync());
        if (names.isNotEmpty) found[file.uri.pathSegments.last] = names;
      }

      expect(found, _harmlessState, reason: 'Use Session.keep, or add it to _harmlessState');
    });

    test('that search finds each way to declare one', () {
      const source = '''
import 'a.dart';
const limit = 3;
typedef Load = Future<void> Function();
final pattern = RegExp('a');
Feed? lastFeed;
Feed sharedFeed = Feed();
late Feed lateFeed;
var guessed = Feed();
Map<String, List<Feed>> byName = {};
final Future<void> Function() load = () async {};
({int a, Feed b})? pair;
Feed get current => Session.current.keep(Feed.new);
Feed create() => Feed();
Future<void> save(
  Feed feed,
) async {
  final local = Feed();
}

class Feed extends Object {
  static const size = 1;
  static Feed? shown;
  static final Feed instance = Feed();
  static Feed of(Object context) => Feed();
  final held = 1;
}
''';

      expect(_longLivedVariables(source), {
        'lastFeed', 'sharedFeed', 'lateFeed', 'guessed', 'byName', 'load', 'pair', //
        'shown', 'instance',
      });
    });

    test('none writes files, databases or secrets of its own', () {
      final storage = RegExp(
        r'\b(?:writeAs(?:String|Bytes)(?:Sync)?|openWrite|FileMode|createTemp|getTemporaryDirectory|'
        r'getApplication\w+Directory|FlutterSecureStorage|openDatabase|saveWidgetData)\b',
      );
      final writing = {
        for (final file in _forkFiles())
          if (storage.hasMatch(file.readAsStringSync())) file.uri.pathSegments.last,
      };

      expect(writing, _filesThatWriteElsewhere.keys.toSet());
    });

    test('the session can empty what it keeps', () {
      final sources = _forkFiles().map((file) => file.readAsStringSync()).join('\n');
      final kept = RegExp(r'\.keep\(\s*(?:\(\) => )?(\w+)').allMatches(sources).map((m) => m[1]!);
      final notEmptied = kept.toSet().difference(_keptServices).where(
            (name) => !RegExp('class $name [^{]*implements LocalData').hasMatch(sources),
          );

      expect(kept, contains('MerchantCache'));
      expect(notEmptied, isEmpty);
    });
  });

  test('signing out deletes the caches, in memory and on the phone', () async {
    _signIn('anna');
    await _untilReady();
    await fillCaches();
    expect(await _storedKeys(), contains('fork.bills.v1'));

    await Session.end();

    expect(await _storedKeys(), {..._deviceSettings.keys, 'fork.session_owner'});
    expect(fileCalls, ['deleteAll']);
    _signIn('ben');
    await _untilReady();
    await expectNothingKept();
  });

  group('stored merchant logos', () {
    late Directory databases;
    final logo = Uri.parse('https://sure.example/api/v1/merchants/shop/logo?v=1');

    setUp(() {
      databases = Directory.systemTemp.createTempSync('databases');
      FakeSqflite.instance.databasesPath = databases.path;
    });

    tearDown(() {
      FakeSqflite.instance.databasesPath = '/databases';
      databases.deleteSync(recursive: true);
    });

    Future<void> storeLogo() async {
      await MerchantLogoFiles.instance.load(logo, () async => Uint8List.fromList([1]));
      expect(databases.listSync(recursive: true).whereType<File>(), hasLength(1));
    }

    test('go with the sign-out and with the local data', () async {
      for (final delete in [Session.clearLocalData, Session.end]) {
        await storeLogo();
        await delete();
        expect(databases.listSync(recursive: true), isEmpty);
      }
    });

    test('go when someone else signs in after a sign-out that was cut short', () async {
      SharedPreferences.setMockInitialValues({'fork.session_owner': 'https://sure.example|anna'});
      await storeLogo();
      _signIn('ben');
      await _untilReady();
      expect(databases.listSync(recursive: true), isEmpty);
    });

    test('still loading by then are not stored', () async {
      for (final delete in [Session.clearLocalData, Session.end]) {
        final answer = Completer<Uint8List>();
        final loading = MerchantLogoFiles.instance.load(logo, () => answer.future);
        await pumpEventQueue();
        await delete();
        answer.complete(Uint8List.fromList([1]));
        expect(await loading, [1]);
        expect(databases.listSync(recursive: true), isEmpty);
      }
    });
  });

  test('clearing the local data empties the caches of the same session', () async {
    final merchants = MerchantCache.instance;
    await fillCaches();

    await Session.clearLocalData();

    expect(await _storedKeys(), _deviceSettings.keys.toSet());
    await expectNothingKept();
    expect(MerchantCache.instance, same(merchants));
    await merchants.replace([const ManagedMerchant(id: 'shop', name: 'Shop')]);
    expect(await _storedKeys(), contains('fork.merchants.v1'));
  });

  test('what still runs after the sign-out neither stores nor shows its answer', () async {
    _signIn('anna');
    await _untilReady();
    final bills = BillsCache();
    final categories = CategoryCache.instance;
    final merchants = MerchantCache.instance;
    final metas = TransactionMetaStore.instance;
    final answer = Completer<List<ManagedMerchant>>();
    final refreshing = merchants.refresh(() => answer.future);

    await Session.end();
    Future<void> finishLoads() async {
      await bills.save([{'id': 'rent'}]);
      await categories.replace([models.Category(id: 'food', name: 'Food')]);
      metas.record({'id': 'tx', 'excluded': true});
      await pumpEventQueue();
    }

    await finishLoads();
    expect(await _storedKeys(), {..._deviceSettings.keys, 'fork.session_owner'});

    _signIn('ben');
    await finishLoads();
    answer.complete([const ManagedMerchant(id: 'shop', name: 'Shop')]);
    await refreshing;
    await _untilReady();
    await expectNothingKept();
  });

  test('insights still loading for the previous user are not stored', () async {
    _signIn('anna');
    await _untilReady();
    final answer = Completer<http.Response>();
    final client = MockClient((_) => answer.future);
    final feed =
        Session.current.keep(() => InsightsFeed(service: InsightsService(client: client)));
    await feed.open('anna');
    final loading = feed.load('token');
    await Session.end();
    answer.complete(jsonResponse({
      'insights': [insightJson('a')],
      'pagination': {'page': 1, 'per_page': 100, 'total_count': 1, 'total_pages': 1},
    }));
    await loading;

    expect(await _storedKeys(), {..._deviceSettings.keys, 'fork.session_owner'});
    expect(InsightsFeed.instance, isNot(same(feed)));
  });

  test('an unanswered transfer stays, for its user only', () async {
    _signIn('anna');
    await _untilReady();
    await const UnansweredTransferStore(userId: 'anna').save({'amount': '5'});

    await Session.end();
    _signIn('ben');
    await _untilReady();
    await Session.clearLocalData();

    expect(await const UnansweredTransferStore(userId: 'ben').load(), isNull);
    expect(await const UnansweredTransferStore(userId: 'anna').load(), {'amount': '5'});
  });

  test('two API keys are two users', () {
    void signInWithKey(String apiKey) =>
        Session.follow(user: null, tokens: null, apiKey: apiKey, isResumed: false);

    signInWithKey('one');
    final first = Session.current;
    signInWithKey('one');
    expect(Session.current, same(first));
    signInWithKey('two');

    expect(Session.current, isNot(same(first)));
    expect(first.userId, allOf(isNot(Session.current.userId), isNot(contains('one'))));
  });

  group("upstream's cached transactions", () {
    List<Object?> rows() => [for (final row in FakeSqflite.instance.transactions) row['local_id']];

    setUp(() async {
      _signIn('anna');
      await _untilReady();
      FakeSqflite.instance.accounts = [{'id': 'giro'}];
      FakeSqflite.instance.transactions = [
        {'local_id': 'uploaded', 'sync_status': 'synced'},
        {'local_id': 'waiting', 'sync_status': 'pending'},
      ];
      await Session.end();
    });

    test('stay only while they are not uploaded', () {
      expect(rows(), ['waiting']);
      expect(FakeSqflite.instance.accounts, isEmpty);
    });

    test('are uploaded when the same user is back', () async {
      _signIn('anna');
      await _untilReady();
      expect(rows(), ['waiting']);
    });

    test('are never uploaded or shown for someone else', () async {
      _signIn('ben');
      await _untilReady();
      expect(rows(), isEmpty);
    });
  });

  test('the first start of a version that knows sessions keeps the data', () async {
    SharedPreferences.setMockInitialValues({'fork.bills.v1': '[{"id":"rent"}]'});
    _signIn('anna', isResumed: true);
    expect(await BillsCache().load(), [{'id': 'rent'}]);

    SharedPreferences.setMockInitialValues({'fork.bills.v1': '[{"id":"rent"}]'});
    _signIn('ben');
    expect(await BillsCache().load(), isNull);
  });

  test('a transaction sync the sign-out overtook leaves nothing in the cache', () async {
    final page = jsonResponse({
      'transactions': [transactionJson()],
      'pagination': {'page': 1, 'per_page': 100, 'total_count': 1, 'total_pages': 1},
    });
    Future<void> syncDuring(Future<void> Function() change) => http.runWithClient(
          () => SyncService().syncFromServer(accessToken: 't'),
          () => MockClient((_) async {
            await change();
            return page;
          }),
        );

    await syncDuring(() async {});
    expect(FakeSqflite.instance.transactions, hasLength(1));
    await syncDuring(Session.end);
    expect(FakeSqflite.instance.transactions, isEmpty);

    _signIn('anna');
    await _untilReady();
    await syncDuring(() async {
      await Session.end();
      _signIn('ben');
      await _untilReady();
    });
    expect(FakeSqflite.instance.transactions, isEmpty);
  });

  group('AuthProvider', () {
    Future<AuthProvider> startApp() async {
      final auth = AuthProvider();
      while (auth.isInitializing) {
        await Future<void>.delayed(Duration.zero);
      }
      return auth;
    }

    test('starts a session per API key and ends it on signing out', () async {
      await http.runWithClient(
        () async {
          final auth = await startApp();
          expect(await auth.loginWithApiKey(apiKey: 'one'), isTrue);
          final first = Session.current;
          await _untilReady();
          expect(first.userId, startsWith('key:'));
          await fillCaches();

          await auth.logout();
          expect(first.isOver, isTrue);
          expect(await _storedKeys(), {..._deviceSettings.keys, 'fork.session_owner'});
        },
        () => MockClient((_) async => http.Response('{}', 200)),
      );
    });

    test('resumes the stored sign-in with its data', () async {
      SharedPreferences.setMockInitialValues({'fork.bills.v1': '[{"id":"rent"}]'});
      final createdAt = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      FlutterSecureStorage.setMockInitialValues({
        'auth_tokens': jsonEncode({
          'access_token': 'a',
          'refresh_token': 'r',
          'token_type': 'Bearer',
          'expires_in': 3600,
          'created_at': createdAt,
        }),
        'user_data': jsonEncode({'id': 'anna', 'email': 'anna@example.com'}),
      });

      await startApp();

      expect(Session.current.userId, 'anna');
      expect(await BillsCache().load(), [{'id': 'rent'}]);
    });
  });
}
