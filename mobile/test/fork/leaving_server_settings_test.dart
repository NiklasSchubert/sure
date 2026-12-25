import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/sso_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/screens/backend_config_screen.dart';
import 'package:sure_mobile/screens/login_screen.dart';
import 'package:sure_mobile/services/api_config.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/fake_sqflite.dart';
import 'support/app_fonts.dart';

const _secureStorage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

class _Auth extends AuthProvider {
  @override
  Future<List<SsoProvider>?> fetchSsoProviders() async => const [];
}

void main() {
  setUpAll(loadAppFonts);

  for (final (moment, sinceBack) in const [
    ('while the page still closes', Duration(milliseconds: 60)),
    ('after the page has closed', Duration(seconds: 1)),
  ]) {
    testWidgets('a slow save that ends $moment leaves the sign-in with the new server',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      FakeSqflite.install();
      final initialUrl = ApiConfig.baseUrl;
      addTearDown(() => ApiConfig.setBaseUrl(initialUrl));
      final saving = Completer<void>();
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_secureStorage, (call) async {
        if (call.method == 'write') await saving.future;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_secureStorage, null));
      tester.view
        ..physicalSize = const Size(400, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>(
          create: (_) => _Auth(),
          child: MaterialApp(
            theme: SureTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'https://new.example.com');
      await tester.tap(find.text('Continue'));
      await tester.pump();

      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(sinceBack);
      saving.complete();
      await tester.pumpAndSettle();
      expect(find.byType(BackendConfigScreen), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('https://new.example.com'), findsOneWidget);
    });
  }
}
