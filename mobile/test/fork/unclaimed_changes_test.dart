import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/phone_files.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/session_scope.dart';
import 'package:sure_mobile/fork/unanswered_transfer_store.dart';
import 'package:sure_mobile/fork/unsent_changes.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/auth_tokens.dart';
import 'package:sure_mobile/models/user.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/services/api_config.dart';

import '../support/fake_sqflite.dart';
import '../support/transaction_edit_fixtures.dart';
import 'support/transfer_fixtures.dart' show FakeAuthProvider;

const _transfer = {'amount': '5', 'from_account_id': 'giro', 'to_account_id': 'savings'};

final _tokens = AuthTokens(
  accessToken: 'a',
  refreshToken: 'r',
  tokenType: 'Bearer',
  expiresIn: 3600,
  createdAt: 0,
);

typedef _SignIn = ({String? userId, String? apiKey});

const _SignIn _anna = (userId: 'anna', apiKey: null);
const _SignIn _ben = (userId: 'ben', apiKey: null);
const _SignIn _key = (userId: null, apiKey: 'one');
const _SignIn _renewedKey = (userId: null, apiKey: 'two');
const _SignIn _unknown = (userId: null, apiKey: null);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    for (final channel in [PhoneFiles.channel, const MethodChannel('home_widget')]) {
      messenger.setMockMethodCallHandler(channel, (_) async => null);
    }
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    FakeSqflite.install();
    Session.reset();
    ApiConfig.setBaseUrl('https://one.example');
  });

  tearDown(() => ApiConfig.setBaseUrl(ApiConfig.defaultBaseUrl));

  Future<void> signIn(_SignIn who, {bool isResumed = false}) async {
    final userId = who.userId;
    Session.follow(
      user: userId == null
          ? null
          : User(id: userId, email: '', uiLayout: 'dashboard', aiEnabled: false),
      tokens: who.apiKey == null ? _tokens : null,
      apiKey: who.apiKey,
      isResumed: isResumed,
    );
    while (!Session.current.isReady) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Map<String, Object?> row(String localId, {String account = 'giro', String status = 'pending'}) =>
      {...cachedTransaction().toDatabaseMap(), 'local_id': localId, 'account_id': account, 'sync_status': status};

  List<Object?> rows() => [for (final row in FakeSqflite.instance.transactions) row['local_id']];

  Future<Map<String, Object?>?> ownTransfer() =>
      UnansweredTransferStore(userId: Session.current.userId ?? '').load();

  Future<void> leaveBehind({bool signsOut = true}) async {
    FakeSqflite.instance.transactions = [
      row('sent', status: 'synced'),
      row('new'),
      row('refused', status: 'failed'),
      row('deleted', status: 'pending_delete'),
    ];
    await UnansweredTransferStore(userId: Session.current.userId ?? '').save(_transfer);
    if (signsOut) await Session.end();
  }

  const unsent = ['new', 'refused', 'deleted'];

  test('the same user at another server address keeps them, and the transfer', () async {
    await signIn(_anna);
    await leaveBehind();
    ApiConfig.setBaseUrl('https://two.example');
    await signIn(_anna);

    expect(Session.current.unclaimed, isNull);
    expect(rows(), unsent);
    expect(await ownTransfer(), _transfer);
  });

  test('a stored user that cannot be read changes nothing', () async {
    await signIn(_anna);
    await leaveBehind(signsOut: false);
    Session.reset();
    await signIn(_unknown, isResumed: true);

    expect(Session.current.unclaimed, isNull);
    expect(rows(), ['sent', ...unsent]);
    expect(await ownTransfer(), _transfer);

    await Session.end();
    await signIn(_anna);
    expect(Session.current.unclaimed, isNull);
    expect(rows(), unsent);
  });

  test('another known user never gets to see them', () async {
    await signIn(_anna);
    await leaveBehind();
    await signIn(_ben);

    expect(Session.current.unclaimed, isNull);
    expect(rows(), isEmpty);
    expect(await ownTransfer(), isNull);
  });

  for (final (change, before, after) in [
    ('a renewed API key', _key, _renewedKey),
    ('an answer without a user', _anna, _unknown),
    ('two answers without a user', _unknown, _unknown),
    ('a user after an API key', _key, _anna),
  ]) {
    test('$change deletes nothing without asking, also after a restart', () async {
      await signIn(before);
      await leaveBehind();
      await signIn(after);

      expect(rows(), unsent);
      expect(Session.current.unclaimed?.count, 4);

      Session.reset();
      await signIn(after, isResumed: true);
      expect(rows(), unsent);
      expect(Session.current.unclaimed?.count, 4);
    });
  }

  test('nothing left behind asks nothing', () async {
    await signIn(_key);
    FakeSqflite.instance.transactions = [row('sent', status: 'synced')];
    await Session.end();
    await signIn(_renewedKey);

    expect(Session.current.unclaimed, isNull);
    expect(rows(), isEmpty);
  });

  test('what is kept belongs to the new sign-in from then on', () async {
    await signIn(_key);
    await leaveBehind();
    await signIn(_renewedKey);
    final unclaimed = Session.current.unclaimed!;
    final isSettled = await Session.current.settle(kept: unclaimed.inAccounts({'giro', 'savings'}));

    expect(isSettled, isTrue);
    expect(Session.current.unclaimed, isNull);
    expect(rows(), unsent);
    expect(await ownTransfer(), _transfer);
    expect(
      (await SharedPreferences.getInstance())
          .getKeys()
          .where((key) => key.startsWith(UnansweredTransferStore.prefsKey)),
      hasLength(1),
    );
    await Session.end();
    await signIn(_renewedKey);
    expect(Session.current.unclaimed, isNull);
    expect(rows(), unsent);
  });

  test('a transfer discarded for someone else waits for the user it is known to be of', () async {
    await signIn(_anna);
    await leaveBehind();
    await signIn(_key);
    await Session.current.settle(kept: UnclaimedChanges.none);

    expect(rows(), isEmpty);
    expect(await ownTransfer(), isNull);
    expect(await const UnansweredTransferStore(userId: 'anna').load(), _transfer);
  });

  test('a transfer stored with a server address is still found', () async {
    SharedPreferences.setMockInitialValues({
      '${UnansweredTransferStore.prefsKey}:https://old.example:anna': '{"amount":"5"}',
    });
    const store = UnansweredTransferStore(userId: 'anna');
    expect(await store.load(), {'amount': '5'});
    expect(await const UnansweredTransferStore(userId: '').load(), isNull);

    await store.clear();
    expect(await store.load(), isNull);
  });

  group('the question', () {
    late http.Response Function() accounts;

    setUp(() {
      accounts = () => jsonResponse({
            'accounts': [
              for (final id in ['giro', 'savings'])
                {
                  'id': id,
                  'name': id,
                  'balance': '€1.00',
                  'currency': 'EUR',
                  'account_type': 'depository',
                },
            ],
            'pagination': {'page': 1, 'per_page': 100, 'total_count': 2, 'total_pages': 1},
          });
    });

    Future<void> onQuestion(
      WidgetTester tester,
      Future<void> Function() body, {
      String language = 'en',
    }) =>
        http.runWithClient(() async {
          await tester.runAsync(() async {
            await signIn(_key);
            FakeSqflite.instance.transactions = [row('own'), row('foreign', account: 'other')];
            await Session.end();
            await signIn(_renewedKey);
          });
          await tester.pumpWidget(
            ChangeNotifierProvider<AuthProvider>.value(
              value: FakeAuthProvider(),
              child: MaterialApp(
                locale: Locale(language),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const SessionScope(child: Text('Home')),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await body();
        }, () => MockClient((_) async => accounts()));

    testWidgets('offers to keep only what is in the own accounts', (tester) async {
      await onQuestion(tester, () async {
        expect(find.text('Home'), findsNothing);
        expect(find.textContaining('2 new or deleted transactions are not'), findsOneWidget);
        expect(find.textContaining('1 of them'), findsOneWidget);

        await tester.tap(find.text('Keep 1'));
        await tester.pumpAndSettle();

        expect(find.text('Home'), findsOneWidget);
        expect(rows(), ['own']);
      });
    });

    testWidgets('discards everything when told so, in German', (tester) async {
      await onQuestion(tester, language: 'de', () async {
        expect(find.text('1 behalten'), findsOneWidget);
        await tester.tap(find.text('Verwerfen'));
        await tester.pumpAndSettle();

        expect(find.text('Home'), findsOneWidget);
        expect(rows(), isEmpty);
      });
    });

    testWidgets('offers nothing to keep until the accounts are known', (tester) async {
      final loaded = accounts;
      accounts = () => http.Response('', 500);
      await onQuestion(tester, () async {
        expect(find.textContaining('could not be loaded'), findsOneWidget);
        expect(find.textContaining('Keep'), findsNothing);
        expect(rows(), ['own', 'foreign']);

        accounts = loaded;
        await tester.tap(find.text('Try Again'));
        await tester.pumpAndSettle();
        expect(find.text('Keep 1'), findsOneWidget);
      });
    });
  });

  group('a dialog', () {
    Future<void> pump(WidgetTester tester, Widget warning) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AlertDialog(content: warning),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('only asks when everything is sent', (tester) async {
      FakeSqflite.instance.transactions = [row('sent', status: 'synced')];
      await pump(tester, UnsentChangesWarning.signOut('Abmelden?'));

      expect(find.byType(Text), findsOneWidget);
      expect(find.text('Abmelden?'), findsOneWidget);
    });

    testWidgets('says what signing out does to unsent changes', (tester) async {
      FakeSqflite.instance.transactions = [row('new'), row('sent', status: 'synced')];
      await pump(tester, UnsentChangesWarning.signOut('Abmelden?'));

      expect(find.text('Abmelden?'), findsOneWidget);
      expect(find.textContaining('1 neue oder gelöschte Transaktion ist noch nicht'), findsOneWidget);
      expect(find.textContaining('jemand anderes'), findsOneWidget);
    });

    testWidgets('says that clearing the data loses them', (tester) async {
      FakeSqflite.instance.transactions = [row('new'), row('refused', status: 'failed')];
      await pump(tester, UnsentChangesWarning.clearData('Löschen?'));

      expect(find.textContaining('2 neue oder gelöschte Transaktionen sind'), findsOneWidget);
      expect(find.textContaining('endgültig verloren'), findsOneWidget);
    });
  });
}
