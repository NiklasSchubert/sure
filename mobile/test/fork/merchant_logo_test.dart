import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_logo.dart';
import 'package:sure_mobile/fork/managed_account.dart';
import 'package:sure_mobile/fork/managed_merchant.dart';
import 'package:sure_mobile/fork/merchant_cache.dart';
import 'package:sure_mobile/fork/merchant_logo.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/services/api_config.dart';

import '../support/fake_sqflite.dart';
import 'support/managed_account_fixtures.dart';

class _SignedInAuthProvider extends ChangeNotifier implements AuthProvider {
  String? token = 'secret';
  int tokenRequests = 0;

  @override
  Future<String?> getValidAccessToken() async {
    tokenRequests++;
    return token;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  const external = ManagedMerchant(id: 'shop', name: 'shop', logoUrl: 'https://logo.example/shop.png');
  // As a server names itself that does not know its address behind a proxy
  const uploaded = ManagedMerchant(
    id: 'shop',
    name: 'shop',
    logoUrl: 'http://internal:3000/api/v1/merchants/shop/logo?v=abc%3D',
  );

  late List<http.BaseRequest> requests;
  late http.Response answer;
  late _SignedInAuthProvider auth;
  late http.Client client;
  late String originalBaseUrl;
  late Directory databases;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
    FakeSqflite.install();
    databases = Directory.systemTemp.createTempSync('databases');
    FakeSqflite.instance.databasesPath = databases.path;
    originalBaseUrl = ApiConfig.baseUrl;
    ApiConfig.setBaseUrl('https://sure.example');
    PaintingBinding.instance.imageCache.clear();
    requests = [];
    answer = http.Response.bytes(_png, 200);
    auth = _SignedInAuthProvider();
    client = MockClient((request) async {
      requests.add(request);
      return answer;
    });
  });

  tearDown(() {
    ApiConfig.setBaseUrl(originalBaseUrl);
    databases.deleteSync(recursive: true);
    MerchantLogoImage.clock = DateTime.now;
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: auth,
          child: MaterialApp(home: Center(child: child)),
        ),
      );
      // Decoding runs outside the test's clock
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
  }

  Finder logo() => find.byType(RawImage);
  Iterable<File> storedFiles() => databases.listSync(recursive: true).whereType<File>();

  testWidgets('an uploaded logo is asked of the own server with the token', (tester) async {
    await pump(tester, MerchantAvatar(merchant: uploaded, client: client));

    expect(requests.single.url, Uri.parse('https://sure.example/api/v1/merchants/shop/logo?v=abc%3D'));
    expect(requests.single.headers['Authorization'], 'Bearer secret');
    expect(requests.single.followRedirects, isFalse);
    expect(logo(), findsOneWidget);
    expect(find.text('S'), findsNothing);
  });

  testWidgets('so is the uploaded icon of an account', (tester) async {
    final account = ManagedAccount.fromJson(accountDetails(changes: {
      'logo': {'url': 'http://internal:3000/api/v1/accounts/acc/logo?v=1', 'removable': true},
    }));
    await pump(tester, AccountLogo(account: account, client: client));

    expect(requests.single.url, Uri.parse('https://sure.example/api/v1/accounts/acc/logo?v=1'));
    expect(requests.single.headers['Authorization'], 'Bearer secret');
    expect(logo(), findsOneWidget);
    expect(storedFiles(), isEmpty);
  });

  testWidgets('no other host gets the token', (tester) async {
    await pump(tester, MerchantAvatar(merchant: external, client: client));

    expect(requests.single.url, Uri.parse('https://logo.example/shop.png'));
    expect(requests.single.headers, isEmpty);
    expect(auth.tokenRequests, 0);
    expect(logo(), findsOneWidget);
  });

  testWidgets('the logo of another merchant on a foreign host is no uploaded one', (tester) async {
    const odd = ManagedMerchant(
      id: 'shop',
      name: 'shop',
      logoUrl: 'https://evil.example/api/v1/merchants/other/logo',
    );
    await pump(tester, MerchantAvatar(merchant: odd, client: client));

    expect(requests.single.url.host, 'evil.example');
    expect(requests.single.headers, isEmpty);
  });

  testWidgets('shows the initial without a usable logo', (tester) async {
    for (final logoUrl in [null, '', 'ftp://logo.example/a.png', '/logo.png', 'http://[broken']) {
      await pump(
        tester,
        MerchantAvatar(
          merchant: ManagedMerchant(id: 'shop', name: 'shop', logoUrl: logoUrl),
          client: client,
        ),
      );
      expect(find.text('S'), findsOneWidget, reason: '$logoUrl');
    }
    expect(requests, isEmpty);
  });

  group('a logo that cannot be loaded', () {
    for (final (name, broken, wait) in [
      ('missing', http.Response('', 404), const Duration(minutes: 10)),
      ('unreadable', http.Response('<svg/>', 200), const Duration(minutes: 10)),
      ('unavailable', http.Response('', 503), const Duration(seconds: 30)),
    ]) {
      testWidgets('($name) shows the initial and is asked for again after $wait', (tester) async {
        final merchant =
            ManagedMerchant(id: name, name: 'shop', logoUrl: 'https://logo.example/$name.png');
        Future<void> showAgain() async {
          await tester.pumpWidget(const SizedBox());
          await pump(tester, MerchantAvatar(merchant: merchant, client: client));
        }

        final start = DateTime(2026);
        MerchantLogoImage.clock = () => start;
        answer = broken;
        await showAgain();
        expect(find.text('S'), findsOneWidget);
        expect(logo(), findsNothing);

        answer = http.Response.bytes(_png, 200);
        MerchantLogoImage.clock = () => start.add(wait - const Duration(seconds: 1));
        await showAgain();
        expect(find.text('S'), findsOneWidget);
        expect(requests, hasLength(1));

        MerchantLogoImage.clock = () => start.add(wait);
        await showAgain();
        expect(find.text('S'), findsNothing);
        expect(requests, hasLength(2));
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('a logo of the own server shows from the phone without a connection', (tester) async {
    await pump(tester, MerchantAvatar(merchant: uploaded, client: client));
    expect(storedFiles().single.readAsBytesSync(), _png);

    // As after a restart
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    final offline = MockClient((_) => throw http.ClientException('offline'));
    await pump(tester, const SizedBox());
    await pump(tester, MerchantAvatar(merchant: uploaded, client: offline));

    expect(logo(), findsOneWidget);
    expect(requests, hasLength(1));
  });

  testWidgets('no logo from elsewhere is stored', (tester) async {
    await pump(tester, MerchantAvatar(merchant: external, client: client));

    expect(logo(), findsOneWidget);
    expect(storedFiles(), isEmpty);
  });

  group('a well-known brand', () {
    const brandfetchUrl = 'https://cdn.brandfetch.io/netflix.com/icon/w/40/h/40?c=x';
    ManagedMerchant netflix(String? logoUrl) =>
        ManagedMerchant(id: 'shop', name: 'Netflix', logoUrl: logoUrl);

    testWidgets('has its logo without a request, before the one of Brandfetch', (tester) async {
      for (final logoUrl in [null, brandfetchUrl]) {
        await pump(tester, MerchantAvatar(merchant: netflix(logoUrl), client: client));
        expect(find.byType(SvgPicture), findsOneWidget, reason: '$logoUrl');
      }
      expect(requests, isEmpty);
    });

    testWidgets('gives way to a logo of the server, and stands in when that fails', (tester) async {
      await pump(tester, MerchantAvatar(merchant: netflix(uploaded.logoUrl), client: client));
      expect(logo(), findsOneWidget);
      expect(find.byType(SvgPicture), findsNothing);

      answer = http.Response('', 404);
      final other = netflix('https://logo.example/gone.png');
      await pump(tester, MerchantAvatar(merchant: other, client: client));
      expect(find.byType(SvgPicture), findsOneWidget);
    });

    testWidgets('Brandfetch is asked for all others', (tester) async {
      const unknown = ManagedMerchant(id: 'shop', name: 'shop', logoUrl: brandfetchUrl);
      await pump(tester, MerchantAvatar(merchant: unknown, client: client));

      expect(requests.single.url.host, 'cdn.brandfetch.io');
      expect(logo(), findsOneWidget);
      expect(storedFiles(), isEmpty);
    });
  });

  group('storing the logos ahead', () {
    ManagedMerchant withLogo(String id, String version) => ManagedMerchant(
          id: id,
          name: id,
          logoUrl: 'https://sure.example/api/v1/merchants/$id/logo?v=$version',
        );
    Future<void> store(List<ManagedMerchant> merchants) =>
        storeMerchantLogos(merchants, accessToken: 'secret', client: client);
    List<String> asked() => [for (final request in requests) request.url.toString()];

    test('asks for each once, and deletes old versions and those of gone merchants', () async {
      await store([withLogo('a', '1'), external, withLogo('b', '1')]);
      expect(asked(), [
        'https://sure.example/api/v1/merchants/a/logo?v=1',
        'https://sure.example/api/v1/merchants/b/logo?v=1',
      ]);
      expect(requests.first.headers['Authorization'], 'Bearer secret');
      expect(storedFiles(), hasLength(2));

      requests.clear();
      await store([withLogo('a', '2')]);
      expect(asked(), ['https://sure.example/api/v1/merchants/a/logo?v=2']);
      expect(storedFiles(), hasLength(1));
    });

    test('skips a missing logo, but stops when the server does not answer', () async {
      answer = http.Response('', 404);
      await store([withLogo('a', '1'), withLogo('b', '1')]);
      expect(requests, hasLength(2));

      for (final status in [401, 429, 503]) {
        requests.clear();
        answer = http.Response('', status);
        await store([withLogo('a', '1'), withLogo('b', '1')]);
        expect(requests, hasLength(1), reason: '$status');
      }
      expect(storedFiles(), isEmpty);
    });

    group('with an API key', () {
      final start = DateTime(2026);

      // As the server counts them, down to the 50 that are left for the rest
      setUp(() {
        ApiConfig.setApiKeyAuth('key');
        MerchantLogoImage.clock = () => start;
        client = MockClient((request) async {
          requests.add(request);
          return http.Response.bytes(_png, 200, headers: {
            'x-ratelimit-remaining': '${53 - requests.length}',
            'x-ratelimit-reset': '600',
          });
        });
      });

      tearDown(ApiConfig.clearApiKeyAuth);

      final merchants = [for (var i = 0; i < 6; i++) withLogo('shop$i', '1')];

      test('leaves the rest of the app its requests until the hour is over', () async {
        await store(merchants);
        expect(requests, hasLength(3));

        MerchantLogoImage.clock = () => start.add(const Duration(seconds: 599));
        await store(merchants);
        expect(requests, hasLength(3));

        MerchantLogoImage.clock = () => start.add(const Duration(seconds: 600));
        await store(merchants);
        expect(requests, hasLength(4));
      });

      testWidgets('avatars on the screen leave them too, though all ask at once', (tester) async {
        await pump(
          tester,
          Column(
            children: [
              for (final merchant in merchants) MerchantAvatar(merchant: merchant, client: client),
            ],
          ),
        );
        expect(requests, hasLength(3));
        expect(logo(), findsNWidgets(3));

        await tester.runAsync(() => store(merchants));
        expect(requests, hasLength(3));
      });
    });

    group('on a phone where they take up all the room', () {
      setUp(() async {
        await store([withLogo('a', '1')]);
        requests.clear();
        storedFiles().single.openSync(mode: FileMode.append)
          ..truncateSync(20 * 1024 * 1024 - _png.length + 1)
          ..closeSync();
      });

      test('stores no more and asks for no more', () async {
        await store([withLogo('a', '1'), withLogo('b', '1'), withLogo('c', '1')]);
        expect(asked(), ['https://sure.example/api/v1/merchants/b/logo?v=1']);
        expect(storedFiles(), hasLength(1));
      });

      testWidgets('still shows those on the screen', (tester) async {
        await pump(tester, MerchantAvatar(merchant: withLogo('b', '1'), client: client));
        expect(logo(), findsOneWidget);
        expect(storedFiles(), hasLength(1));
      });

      test('uses the room to the last byte', () async {
        storedFiles().single.openSync(mode: FileMode.append)
          ..truncateSync(20 * 1024 * 1024 - _png.length)
          ..closeSync();
        await store([withLogo('a', '1'), withLogo('b', '1'), withLogo('c', '1')]);
        expect(storedFiles(), hasLength(2));
      });
    });

    test('stops at the sign-out', () async {
      client = MockClient((request) async {
        requests.add(request);
        await Session.end();
        return answer;
      });
      await store([withLogo('a', '1'), withLogo('b', '1')]);
      expect(requests, hasLength(1));
      expect(storedFiles(), isEmpty);
    });

    test('asks for none without a place to store them', () async {
      FakeSqflite.instance.databasesPath = '/proc/none';
      await store([withLogo('a', '1')]);
      expect(requests, isEmpty);
    });
  });

  testWidgets('does not ask for an uploaded logo when signed out', (tester) async {
    auth.token = null;
    const signedOut = ManagedMerchant(
      id: 'signed-out',
      name: 'shop',
      logoUrl: 'https://sure.example/api/v1/merchants/signed-out/logo',
    );
    await pump(tester, MerchantAvatar(merchant: signedOut, client: client));

    expect(requests, isEmpty);
    expect(find.text('S'), findsOneWidget);
  });

  testWidgets('the badge follows the cache and shows nothing without a logo', (tester) async {
    final cache = MerchantCache();
    Widget badge() => MerchantLogoBadge(
          merchantId: 'shop',
          cache: cache,
          client: client,
          child: const Text('avatar'),
        );

    await pump(tester, badge());
    expect(find.text('avatar'), findsOneWidget);
    expect(logo(), findsNothing);

    await cache.replace([external]);
    await pump(tester, badge());
    expect(logo(), findsOneWidget);

    await cache.replace([const ManagedMerchant(id: 'shop', name: 'shop')]);
    await tester.pump();
    expect(logo(), findsNothing);
    expect(find.text('S'), findsNothing);
  });
}
