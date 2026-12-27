import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/instance_settings_screen.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/strings/administration_strings.dart';

import '../support/messages.dart';
import 'support/administration_server.dart';

void main() {
  const strings = AdministrationStrings(Locale('en'));
  late AdministrationServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
    server = AdministrationServer();
  });

  Future<void> openGroup(WidgetTester tester, Map<String, dynamic> group) async {
    server.serveSettings(group);
    await server.pump(tester, InstanceSettingsScreen(service: server.service));
    await tester.tap(find.text(group['title'] as String));
    await tester.pumpAndSettle();
  }

  void answerChange(Map<String, dynamic> group, {String? notice}) =>
      server.answer('PATCH instance_settings/${group['key']}', {'group': group, 'notice': notice});

  Object change(String key, Object? value) => [
        'PATCH',
        'instance_settings/sync',
        {
          'setting': {key: value},
        },
      ];

  Future<void> enter(WidgetTester tester, String label, String text) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), text);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
  }

  testWidgets('a switch saves at once and shows what the server made of it', (tester) async {
    await openGroup(tester, settingGroup([settingField('auto', 'switch', value: false, hint: 'Hint')]));
    expect(find.text('Hint'), findsOneWidget);
    answerChange(
      settingGroup([
        settingField('auto', 'switch', value: true),
        settingField('at', 'time', value: '02:22'),
      ]),
      notice: 'Saved, but not scheduled',
    );

    await flip(tester, 'Label of auto');

    expect(server.writes, [change('auto', true)]);
    expect(switchOf(tester, 'Label of auto').value, isTrue);
    expect(find.text('02:22'), findsOneWidget);
    expectPlainMessage(tester, 'Saved, but not scheduled');
  });

  testWidgets('sends typed and chosen values', (tester) async {
    final group = settingGroup([
      settingField('days', 'number', placeholder: '7'),
      settingField('url', 'url', value: 'https://old.example.com'),
      settingField('mode', 'choice', value: 'a', choices: [settingChoice('a'), settingChoice('b')]),
    ]);
    await openGroup(tester, group);
    answerChange(group);
    expect(find.text(strings.byDefault('7')), findsOneWidget);
    expect(find.text('Choice a'), findsOneWidget);

    await enter(tester, 'Label of days', '9');
    await enter(tester, 'Label of url', 'https://new.example.com');
    await choose(tester, 'Label of mode', 'Choice b');

    expect(server.writes, [
      change('days', '9'),
      change('url', 'https://new.example.com'),
      change('mode', 'b'),
    ]);
  });

  group('on a German phone', () {
    setUp(() {
      final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
      dispatcher.localeTestValue = const Locale('de', 'DE');
      addTearDown(dispatcher.clearLocaleTestValue);
    });

    testWidgets('numbers are shown and typed as usual there', (tester) async {
      final group = settingGroup([
        settingField('rate', 'decimal', value: 0.25),
        settingField('tokens', 'number', value: 512),
      ]);
      await openGroup(tester, group);
      answerChange(group);
      expect(find.text('0,25'), findsOneWidget);

      await enter(tester, 'Label of rate', '0,8');
      await enter(tester, 'Label of tokens', '4.096');
      await enter(tester, 'Label of rate', 'viel');

      expect(server.writes, [
        change('rate', '0.8'),
        change('tokens', '4096'),
        change('rate', 'viel'),
      ]);
    });
  });

  testWidgets('a setting that is gone says so and shows what is left', (tester) async {
    await openGroup(
      tester,
      settingGroup([settingField('auto', 'switch', value: false), settingField('url', 'url')]),
    );
    server
      ..serveSettings(settingGroup([settingField('url', 'url')]))
      ..answer('PATCH instance_settings/sync', {'error': 'record_not_found', 'message': 'x'}, 404);

    await flip(tester, 'Label of auto');

    expectErrorMessage(tester, 'This entry no longer exists, or you may not see it any more');
    expect(find.text('Label of auto'), findsNothing);
    expect(find.text('Label of url'), findsOneWidget);
  });

  testWidgets('several choices are ticked one by one', (tester) async {
    final group = settingGroup([
      settingField('providers', 'choices', value: ['a'], choices: [
        settingChoice('a'),
        settingChoice('b', 'Needs a key'),
      ]),
    ]);
    await openGroup(tester, group);
    answerChange(group);
    expect(find.text('Needs a key'), findsOneWidget);

    await tester.tap(find.text('Choice b'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choice a'));
    await tester.pumpAndSettle();

    expect(server.writes, [
      change('providers', ['a', 'b']),
      change('providers', <String>[]),
    ]);
  });

  testWidgets('a stored secret stays hidden, and an empty field keeps it', (tester) async {
    final group = settingGroup([settingField('api_key', 'secret', present: true)]);
    await openGroup(tester, group);
    answerChange(group);
    expect(find.text(strings.isSet), findsOneWidget);

    await tester.tap(find.text('Label of api_key'));
    await tester.pumpAndSettle();
    final entry = tester.widget<EditableText>(find.byType(EditableText));
    expect((entry.obscureText, entry.autocorrect, entry.controller.text), (true, false, ''));
    expect(find.textContaining(strings.secretHint), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);

    await enter(tester, 'Label of api_key', 'new-key');
    expect(server.writes, [change('api_key', 'new-key')]);
    expect(find.textContaining('new-key'), findsNothing);
  });

  testWidgets('a secret is only removed after a question', (tester) async {
    await openGroup(tester, settingGroup([settingField('api_key', 'secret', present: true)]));
    server.answer('DELETE instance_settings/sync/secrets/api_key', {
      'group': settingGroup([settingField('api_key', 'secret')]),
      'notice': null,
    });

    await tester.tap(find.byTooltip(strings.remove));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);

    await tester.tap(find.byTooltip(strings.remove));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, strings.remove));
    await tester.pumpAndSettle();
    expect(server.writes, [
      ['DELETE', 'instance_settings/sync/secrets/api_key'],
    ]);
    expect(find.text('Not set'), findsOneWidget);
    expect(find.byTooltip(strings.remove), findsNothing);
  });

  testWidgets('what the environment fixes cannot be changed', (tester) async {
    await openGroup(
      tester,
      settingGroup([
        settingField('auto', 'switch', value: true, fixed: true),
        settingField('api_key', 'secret', present: true, fixed: true),
        settingField('providers', 'choices', value: ['a'], choices: [settingChoice('a')], fixed: true),
      ]),
    );

    expect(find.textContaining(strings.fixed), findsNWidgets(3));
    expect(switchOf(tester, 'Label of auto').onChanged, isNull);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, 'Label of api_key')).onTap, isNull);
    expect(find.byTooltip(strings.remove), findsNothing);
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).onChanged, isNull);
  });

  testWidgets('a kind this app does not know leads to the browser', (tester) async {
    await openGroup(tester, settingGroup([settingField('color', 'palette', value: 'red')]));

    expect(find.textContaining(strings.onlyInBrowser), findsOneWidget);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, 'Label of color')).onTap, isNull);
  });

  testWidgets('a refused value says why and stays as it was', (tester) async {
    await openGroup(tester, settingGroup([settingField('days', 'number', value: 7)]));
    server.answer(
      'PATCH instance_settings/sync',
      {'error': 'validation_failed', 'message': 'Between 1 and 365'},
      422,
    );

    await enter(tester, 'Label of days', '999');
    expectErrorInSaveBar(tester, 'Between 1 and 365');
  });

  testWidgets('an action runs after its question', (tester) async {
    final group = settingGroup(const [], key: 'maintenance', actions: [
      {
        'key': 'clear_cache',
        'label': 'Clear cache',
        'hint': 'Loads it again',
        'confirm_title': 'Clear it?',
        'confirm_body': 'This takes a while.',
        'destructive': false,
      },
    ]);
    await openGroup(tester, group);
    server.answer('POST instance_settings/maintenance/actions/clear_cache', {
      'group': group,
      'notice': 'Cache is being cleared',
    });

    await tester.tap(find.text('Clear cache'));
    await tester.pumpAndSettle();
    expect(find.text('This takes a while.'), findsOneWidget);
    expect(server.writes, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Clear cache'));
    await tester.pumpAndSettle();

    expect(server.writes, [
      ['POST', 'instance_settings/maintenance/actions/clear_cache', <String, dynamic>{}],
    ]);
    expectPlainMessage(tester, 'Cache is being cleared');
  });

  Map<String, dynamic> signUp(String state) => settingGroup(
        [
          settingField('onboarding_state', 'choice', value: state, choices: [
            settingChoice('open'),
            settingChoice('invite_only'),
          ]),
        ],
        key: 'sign_up',
      );

  testWidgets('invite codes are made, copied and deleted', (tester) async {
    server
      ..answer('GET invite_codes', {'invite_codes': <Object>[]})
      ..answer('POST invite_codes', {'id': 'one', 'token': 'abcd1234'}, 201)
      ..answers['DELETE invite_codes/one'] = (_) => http.Response('', 204);
    await openGroup(tester, signUp('invite_only'));
    await tester.tap(find.text(strings.inviteCodes));
    await tester.pumpAndSettle();
    expect(find.text(strings.noInviteCodes), findsOneWidget);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('abcd1234'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('abcd1234'), findsNothing);
    expect(server.writes.last, ['DELETE', 'invite_codes/one']);
  });

  testWidgets('invite codes appear once they are needed to sign up', (tester) async {
    await openGroup(tester, signUp('open'));
    expect(find.text(strings.inviteCodes), findsNothing);

    answerChange(signUp('invite_only'));
    await choose(tester, 'Label of onboarding_state', 'Choice invite_only');
    expect(find.text(strings.inviteCodes), findsOneWidget);
  });

  testWidgets('nothing of it is kept on the phone', (tester) async {
    await openGroup(tester, settingGroup([settingField('url', 'url', value: 'https://a.example')]));

    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    server.serveSettings(settingGroup([
      settingField('auto', 'switch', value: true, hint: 'A long explanation of the switch'),
      settingField('api_key', 'secret', present: true),
    ]));
    await server.pump(
      tester,
      InstanceSettingsScreen(service: server.service),
      locale: const Locale('de'),
      size: const Size(320, 6000),
      textScale: 2,
    );
    await tester.tap(find.text('Group sync'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(SwitchListTile), findsOneWidget);
  });
}
