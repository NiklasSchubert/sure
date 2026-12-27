import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/ai_prompts_screen.dart';
import 'package:sure_mobile/fork/ai_usage_screen.dart';
import 'package:sure_mobile/fork/classifier_screen.dart';
import 'package:sure_mobile/fork/instance_settings_screen.dart';
import 'package:sure_mobile/fork/server_pages_screen.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/strings/administration_strings.dart';

import 'support/administration_server.dart';

void main() {
  const strings = AdministrationStrings(Locale('en'));
  late AdministrationServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
    server = AdministrationServer();
  });

  void serve(List<String> keys) => server.answer('GET settings_pages', {
        'settings_pages': [
          for (final key in keys) {'key': key, 'label': 'Page $key', 'path': '/web/$key'},
        ],
      });

  Future<void> pump(WidgetTester tester) => server.pump(
        tester,
        ServerPagesScreen(service: server.service, openLink: server.openLink),
      );

  testWidgets('a member gets links only', (tester) async {
    serve(['security', 'guides']);
    await pump(tester);

    expect(find.text(strings.inApp), findsNothing);
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(find.text('Passkeys and security keys'), findsOneWidget);
    await tester.tap(find.text('Page guides'));
    await tester.pumpAndSettle();
    expect(server.openedPages.single.path, '/web/guides');
  });

  testWidgets('what the app can do itself is no link', (tester) async {
    serve(['ai_prompts', 'classifier', 'llm_usage', 'self_hosting', 'api_keys']);
    await pump(tester);

    expect(find.byIcon(Icons.open_in_new), findsNWidgets(2));
    await tester.tap(find.text(strings.tuneClassifier));
    await tester.pumpAndSettle();
    expect(server.openedPages.single.path, '/web/classifier');
  });

  for (final (key, title, screen) in [
    ('ai_prompts', strings.prompts, AiPromptsScreen),
    ('classifier', strings.classifier, ClassifierScreen),
    ('llm_usage', strings.usage, AiUsageScreen),
    ('self_hosting', strings.selfHosting, InstanceSettingsScreen),
  ]) {
    testWidgets('$key opens in the app for those who may use it', (tester) async {
      serve(['guides']);
      await pump(tester);
      expect(find.text(title), findsNothing);

      serve([key]);
      await tester.pumpWidget(const SizedBox());
      await pump(tester);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.byType(screen), findsOneWidget);
    });
  }

  testWidgets('an older server says so', (tester) async {
    await pump(tester);

    expect(find.textContaining('cannot change settings from the app yet'), findsOneWidget);
  });

  group('AI prompts', () {
    Map<String, dynamic> prompt({String text = 'Default', bool custom = false, String? warning}) => {
          'key': 'chat_system',
          'title': 'Chat',
          'subtitle': 'How the assistant behaves',
          'provider': null,
          'text': text,
          'default_text': 'Default',
          'custom': custom,
          'warning': warning,
        };

    void servePrompt(Map<String, dynamic> prompt) => server.answer('GET ai_prompts', {
          'max_length': 20000,
          'prompts': [prompt],
        });

    testWidgets('changes a text and shows its warning', (tester) async {
      servePrompt(prompt());
      server.answer('PATCH ai_prompts/chat_system',
          prompt(text: 'Be brief', custom: true, warning: 'Format is gone'));
      await server.pump(tester, AiPromptsScreen(service: server.service));
      expect(find.textContaining(strings.defaultPrompt), findsOneWidget);
      expect(find.byTooltip(strings.resetPrompt), findsNothing);

      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Be brief');
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      expect(server.writes, [
        ['PATCH', 'ai_prompts/chat_system', {'text': 'Be brief'}],
      ]);
      expect(find.textContaining(strings.customPrompt), findsOneWidget);
      expect(find.textContaining('Format is gone'), findsOneWidget);
    });

    testWidgets('goes back to the default after a question', (tester) async {
      servePrompt(prompt(text: 'Be brief', custom: true));
      server.answer('PATCH ai_prompts/chat_system', prompt());
      await server.pump(tester, AiPromptsScreen(service: server.service));

      await tester.tap(find.byTooltip(strings.resetPrompt));
      await tester.pumpAndSettle();
      expect(server.writes, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, strings.resetPrompt));
      await tester.pumpAndSettle();

      expect(server.writes, [
        ['PATCH', 'ai_prompts/chat_system', {'text': ''}],
      ]);
      expect(find.textContaining(strings.defaultPrompt), findsOneWidget);
    });

    testWidgets('an API key cannot change it', (tester) async {
      servePrompt(prompt(text: 'Be brief', custom: true));
      server.answer('PATCH ai_prompts/chat_system', {'error': 'app_sign_in_required'}, 403);
      await server.pump(tester, AiPromptsScreen(service: server.service));

      await tester.tap(find.byTooltip(strings.resetPrompt));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, strings.resetPrompt));
      await tester.pumpAndSettle();

      expect(find.textContaining('signed in with an API key'), findsOneWidget);
      expect(find.textContaining(strings.customPrompt), findsOneWidget);
    });
  });

  group('classifier', () {
    Map<String, dynamic> rule(bool isActive) => {
          'id': 'bayes_categorize',
          'name': 'Category classifier',
          'label': 'Categorize',
          'hint': 'After each sync',
          'active': isActive,
          'exists': true,
        };

    setUp(() => server.answer('GET classifier_rules', {
          'classifier_rules': [rule(false)],
        }));

    testWidgets('switches', (tester) async {
      server.answer('PATCH classifier_rules/bayes_categorize', rule(true));
      await server.pump(tester, ClassifierScreen(service: server.service));
      expect(switchOf(tester, 'Categorize').value, isFalse);

      await flip(tester, 'Categorize');

      expect(server.writes, [
        ['PATCH', 'classifier_rules/bayes_categorize', {'active': true}],
      ]);
      expect(switchOf(tester, 'Categorize').value, isTrue);
    });

    testWidgets('asks before it adds a rule that was deleted', (tester) async {
      server.answers['PATCH classifier_rules/bayes_categorize'] = (request) =>
          request.body.contains('add_missing_rule')
              ? jsonResponse(rule(true))
              : jsonResponse({'error': 'rule_missing', 'message': 'Gone'}, 409);
      await server.pump(tester, ClassifierScreen(service: server.service));

      await flip(tester, 'Categorize');
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(server.writes, hasLength(1));
      expect(switchOf(tester, 'Categorize').value, isFalse);

      await flip(tester, 'Categorize');
      await tester.tap(find.text(strings.addRule));
      await tester.pumpAndSettle();
      expect(server.writes.last.last, {'active': true, 'add_missing_rule': true});
      expect(switchOf(tester, 'Categorize').value, isTrue);
    });
  });

  group('AI usage', () {
    Map<String, dynamic> usage({int calls = 2}) => {
          'prices_checked_on': '2026-01-02',
          'total_calls': calls,
          'calls_with_cost': 1,
          'total_tokens': 1240,
          'total_cost': 1.5,
          'by_operation': [
            {'name': 'Chat', 'cost': 1.5},
          ],
          'by_model': <Object>[],
          'calls': [
            for (final (status, cost) in [('succeeded', 0.0123), ('succeeded', null), ('failed', null)])
              {
                'created_at': '2026-03-04T10:20:00Z',
                'operation': 'Task',
                'model': 'gpt',
                'status': status,
                'prompt_tokens': 100,
                'completion_tokens': 20,
                'estimated_cost': cost,
              },
          ],
        };

    Future<void> pumpUsage(WidgetTester tester) => server.pump(
          tester,
          AiUsageScreen(service: server.service),
        );

    Map<String, String> period() => {...server.requests.last.url.queryParameters}..remove('locale');

    testWidgets('sums up a period and loads another', (tester) async {
      server.answer('GET ai_usage', usage());
      await pumpUsage(tester);

      expect(period(), {'days': '30'});
      expect(find.text(r'$1.50'), findsNWidgets(2));
      expect(find.text(r'$0.0123'), findsOneWidget);
      expect(find.text(strings.unknownPrice), findsOneWidget);
      expect(find.text(strings.failed), findsOneWidget);
      expect(find.textContaining(strings.costKnownFor(1, 2)), findsOneWidget);
      expect(find.text(strings.byModel), findsNothing);

      server.answer('GET ai_usage', usage(calls: 0));
      await choose(tester, strings.period, strings.lastDays(7));
      expect(period(), {'days': '7'});
      expect(find.text(strings.noUsage), findsOneWidget);
    });

    testWidgets('keeps naming the period shown when another fails to load', (tester) async {
      server.answer('GET ai_usage', usage());
      await pumpUsage(tester);
      server.answer('GET ai_usage', null, 502);

      await choose(tester, strings.period, strings.lastDays(7));

      expect(find.text(strings.lastDays(30)), findsOneWidget);
      expect(find.text(strings.lastDays(7)), findsNothing);

      server.answer('GET ai_usage', usage(calls: 0));
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text(strings.lastDays(30)), findsOneWidget);
      await choose(tester, strings.period, strings.lastDays(7));
      expect(find.text(strings.lastDays(7)), findsOneWidget);
    });
  });
}
