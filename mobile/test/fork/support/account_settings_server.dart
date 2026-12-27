import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/account_settings_service.dart';
import 'package:sure_mobile/fork/account_settings_store.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/auth_tokens.dart';
import 'package:sure_mobile/models/user.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import 'account_entries_harness.dart' show jsonResponse;
import 'transfer_fixtures.dart' show FakeAuthProvider;

export 'account_entries_harness.dart' show jsonResponse;

const _userFields = [
  'first_name', 'last_name', 'email', 'picture', 'locale', 'default_account_order', //
  'show_split_grouped', 'show_balance_updates', 'rule_prompts_disabled',
  'preview_features_enabled', 'ai_enabled',
];
const memberFields = [
  'currency', 'country', 'date_format', 'timezone', 'locale', 'month_start_day', //
];
const adminFields = [
  ...memberFields, 'name', 'default_account_sharing', 'enabled_currencies', //
  'investment_contributions_as_spending', 'auto_generate_transaction_names',
];
const previewFields = ['personal_budgets', 'household_budget_enabled', 'manual_reconciliation'];

const _choices = {
  'languages': [
    {'value': 'en', 'label': 'English (en)'},
    {'value': 'de', 'label': 'German (de)'},
  ],
  'timezones': [
    {'value': 'Europe/Berlin', 'label': '(GMT+01:00) Berlin'},
    {'value': 'Etc/UTC', 'label': '(GMT+00:00) UTC'},
  ],
  'countries': [
    {'value': 'DE', 'label': 'Germany'},
    {'value': 'US', 'label': 'United States'},
  ],
  'date_formats': [
    {'value': '%d.%m.%Y', 'label': 'DD.MM.YYYY'},
    {'value': '%Y-%m-%d', 'label': 'YYYY-MM-DD'},
  ],
  'currencies': [
    {'value': 'CHF', 'label': 'Swiss Franc'},
    {'value': 'EUR', 'label': 'Euro'},
    {'value': 'USD', 'label': 'United States Dollar'},
  ],
  'account_orders': [
    {'value': 'name_asc', 'label': 'Name (A-Z)'},
    {'value': 'balance_desc', 'label': 'Balance (high to low)'},
  ],
};

class SettingsAuth extends FakeAuthProvider {
  SettingsAuth() {
    user = User(id: 'ada', email: 'ada@example.com', uiLayout: 'dashboard', aiEnabled: true);
  }

  @override
  Future<void> showChangedUser(User changed) async {
    user = changed;
    notifyListeners();
  }

  @override
  AuthTokens? tokens;

  @override
  Future<void> replaceTokens(Future<AuthTokens> Function(String accessToken) request) async =>
      tokens = await request('token');
}

/// Keeps what it is sent, like the real one.
class AccountSettingsServer {
  final requests = <http.Request>[];
  final SettingsAuth auth;

  AccountSettingsServer({SettingsAuth? auth}) : auth = auth ?? SettingsAuth();

  /// Answers in place of the server while it returns something.
  FutureOr<http.Response?> Function(http.Request request) intercept = (_) => null;

  Map<String, dynamic> user = {
    'id': 'ada',
    'email': 'ada@example.com',
    'unconfirmed_email': null,
    'first_name': 'Ada',
    'last_name': 'Lovelace',
    'display_name': 'Ada Lovelace',
    'role': 'admin',
    'ui_layout': 'dashboard',
    'picture_id': null,
    'locale': null,
    'default_account_order': 'name_asc',
    'show_split_grouped': true,
    'show_balance_updates': false,
    'rule_prompts_disabled': false,
    'preview_features_enabled': false,
    'ai_available': true,
    'ai_enabled': true,
    'changeable_fields': _userFields,
  };
  Map<String, dynamic> household = {
    'name': 'Our home',
    'currency': 'EUR',
    'locale': 'en',
    'date_format': '%d.%m.%Y',
    'country': 'DE',
    'timezone': 'Europe/Berlin',
    'month_start_day': 1,
    'moniker': 'Family',
    'default_account_sharing': 'shared',
    'enabled_currencies': ['EUR', 'USD'],
    'personal_budgets': false,
    'household_budget_enabled': true,
    'investment_contributions_as_spending': true,
    'manual_reconciliation': false,
    'auto_generate_transaction_names': false,
    'role': 'admin',
    'changeable_fields': adminFields,
  };
  List<Map<String, dynamic>> shares = [
    {'id': 'ben', 'name': 'Ben', 'permission': null},
  ];

  late final client = MockClient((request) async {
    requests.add(request);
    return await intercept(request) ?? _answer(request);
  });

  late final store = AccountSettingsStore(service: AccountSettingsService(client: client));

  void switchPreviewOn() {
    user = {...user, 'preview_features_enabled': true};
    household = {...household, 'changeable_fields': [...adminFields, ...previewFields]};
  }

  void becomeMember() {
    user = {...user, 'role': 'member'};
    household = {...household, 'role': 'member', 'changeable_fields': memberFields};
  }

  http.Response _answer(http.Request request) {
    final isRead = request.method == 'GET';
    final isJson = request.headers['content-type']?.startsWith('application/json') ?? false;
    final body = isRead || !isJson || request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Map<String, dynamic>;
    switch (request.url.path) {
      case '/api/v1/users/me':
        if (!isRead) {
          user = {...user, ...body['user'] as Map<String, dynamic>};
          user['display_name'] = '${user['first_name']} ${user['last_name']}';
        }
        return jsonResponse(user);
      case '/api/v1/users/me/email_change':
        user = {...user, 'unconfirmed_email': body['email']};
        return jsonResponse(user);
      case '/api/v1/users/me/email_change/resend':
        return jsonResponse(user);
      case '/api/v1/users/me/picture':
        user = {...user, 'picture_id': request.method == 'DELETE' ? null : 'new'};
        return jsonResponse(user);
      case '/api/v1/family_settings':
        if (!isRead) household = {...household, ...body['family'] as Map<String, dynamic>};
        return jsonResponse(household);
      case '/api/v1/setting_choices':
        return jsonResponse(_choices);
      case '/api/v1/budget_shares':
        return jsonResponse({'budget_shares': shares});
      case '/api/v1/budget_shares/ben':
        shares = [{...shares.single, 'permission': body['permission']}];
        return jsonResponse(shares.single);
    }
    return jsonResponse({'status': 404, 'error': 'Not Found'}, 404);
  }

  /// Method, path and body of every write.
  List<List<Object?>> get writes => [
        for (final request in requests)
          if (request.method != 'GET')
            [
              request.method,
              request.url.path.replaceFirst('/api/v1/', ''),
              request.body.isEmpty ? null : jsonDecode(request.body),
            ],
      ];

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    Locale locale = const Locale('en'),
    Size size = const Size(540, 2400),
    double textScale = 1,
    bool settles = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp(
          theme: SureTheme.light,
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: screen,
        ),
      ),
    );
    if (settles) await tester.pumpAndSettle();
  }
}

/// Picks [choice] in the list that a tap on the row [title] opens.
Future<void> choose(WidgetTester tester, String title, String choice) async {
  await tester.tap(find.widgetWithText(ListTile, title));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, choice).last);
  await tester.pumpAndSettle();
}

SwitchListTile switchOf(WidgetTester tester, String title) =>
    tester.widget(find.widgetWithText(SwitchListTile, title));

Future<void> flip(WidgetTester tester, String title) async {
  await tester.tap(find.widgetWithText(SwitchListTile, title));
  await tester.pumpAndSettle();
}
