import 'dart:convert';

import 'package:flutter/material.dart';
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
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/services/api_config.dart';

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

  setUp(() {
    SharedPreferences.setMockInitialValues({});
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
