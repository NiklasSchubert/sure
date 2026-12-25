import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/screens/backend_config_screen.dart';
import 'package:sure_mobile/services/api_config.dart';

import 'support/app_fonts.dart';
import 'support/phone_harness.dart';

void main() {
  setUpAll(loadAppFonts);
  late String initialUrl;
  setUp(() {
    SharedPreferences.setMockInitialValues({'backend_url': 'https://old.example.com'});
    FlutterSecureStorage.setMockInitialValues({});
    initialUrl = ApiConfig.baseUrl;
  });
  tearDown(() => ApiConfig.setBaseUrl(initialUrl));

  final urlField = find.byType(TextFormField).first;

  Future<void> show(WidgetTester tester, Widget app) async {
    usePhone(tester);
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
  }

  testWidgets('as the first page it has nothing to go back to', (tester) async {
    var saves = 0;
    await show(tester, phoneApp(BackendConfigScreen(onConfigSaved: () => saves++)));
    expect(find.byType(BackButton), findsNothing);
    expect(find.text('https://old.example.com'), findsOneWidget);

    await tester.enterText(urlField, 'https://new.example.com/');
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(saves, 1);
    expect(ApiConfig.baseUrl, 'https://new.example.com');
  });

  testWidgets('opened from the sign-in it can be left without saving', (tester) async {
    await show(
      tester,
      phoneApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const BackendConfigScreen()),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(urlField, 'https://new.example.com');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(ApiConfig.baseUrl, initialUrl);
  });

  testWidgets('a wrong address is refused also when its field is out of sight', (tester) async {
    var saves = 0;
    var requests = 0;
    await http.runWithClient(() async {
      await show(tester, phoneApp(BackendConfigScreen(onConfigSaved: () => saves++)));
      tester.view.physicalSize = const Size(360, 340);
      await tester.pumpAndSettle();
      await tester.ensureVisible(urlField);
      await tester.enterText(urlField, 'sure.example.com');
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(urlField.hitTestable(), findsNothing);

      await tester.tap(find.text('Test Connection'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
    }, () => MockClient((_) async {
          requests++;
          return http.Response('', 200);
        }));
    expect(saves, 0);
    expect(requests, 0);
  });
}
