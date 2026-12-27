import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/managed_merchant.dart';
import 'package:sure_mobile/fork/merchant_enhancement_card.dart';
import 'package:sure_mobile/fork/merchant_enhancement_service.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/messages.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, Object?> _status({bool available = true, bool running = false, int count = 3}) => {
      'available': available,
      'running': running,
      'enhanceable_count': count,
    };

void main() {
  const path = '/api/v1/merchants/enhancement';
  final button = find.ancestor(
    of: find.text('Enhance with AI'),
    matching: find.bySubtype<OutlinedButton>(),
  );
  final runningNotice = find.textContaining('AI is enhancing your provider merchants.');

  late http.Response status;
  late FutureOr<http.Response> Function() onStart;
  late List<String> requests;

  setUp(() {
    status = _json(_status());
    onStart = () => _json({'message': 'started'}, 202);
    requests = [];
  });

  late final client = MockClient((request) async {
    requests.add('${request.method} ${request.url.path}');
    return request.method == 'POST' ? onStart() : status;
  });

  Future<void> pumpCard(WidgetTester tester, {List<ManagedMerchant> merchants = const []}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SureTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MerchantEnhancementCard(
            merchants: merchants,
            accessToken: () async => 'token',
            service: MerchantEnhancementService(client: client),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('starts the enhancement, shows it running and then its end', (tester) async {
    onStart = () {
      status = _json(_status(running: true));
      return _json({'message': 'started'}, 202);
    };
    await pumpCard(tester);
    expect(find.textContaining('3 provider merchants are missing their website.'), findsOneWidget);
    expect(runningNotice, findsNothing);

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(requests, ['GET $path', 'POST $path', 'GET $path']);
    expect(runningNotice, findsOneWidget);
    expect(button, findsNothing);

    status = _json(_status(count: 0));
    await pumpCard(tester, merchants: const [ManagedMerchant(id: 'acme', name: 'Acme')]);
    expect(runningNotice, findsNothing);
    expect(button, findsNothing);
  });

  testWidgets('says why it did not start and can be tried again', (tester) async {
    onStart = () => _json({'error': 'ai_unavailable', 'message': 'AI is switched off'}, 403);
    await pumpCard(tester);

    await tester.tap(button);
    await tester.pumpAndSettle();

    expectErrorMessage(tester, 'AI is switched off');
    expect(tester.widget<OutlinedButton>(button).enabled, isTrue);
  });

  for (final (reason, answer) in [
    ('AI is not available', _json(_status(available: false))),
    ('no website is missing', _json(_status(count: 0))),
    ('the server is older', http.Response('', 404)),
  ]) {
    testWidgets('stays away when $reason', (tester) async {
      status = answer;
      await pumpCard(tester);

      expect(requests, ['GET $path']);
      expect(tester.getSize(find.byType(MerchantEnhancementCard)).height, 0);
    });
  }
}
