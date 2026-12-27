import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/household_members_screen.dart';
import 'package:sure_mobile/fork/household_settings_screen.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/strings/household_members_strings.dart';

import '../support/messages.dart';
import 'support/account_settings_server.dart';

const _link = 'https://sure.example.com/invitations/abc/accept';

void main() {
  const strings = HouseholdMembersStrings(Locale('en'));
  late AccountSettingsServer server;
  late List<Map<String, dynamic>> members;
  late List<Map<String, dynamic>> invitations;
  late List<String> offeredRoles;
  late List<Map<String, dynamic>> results;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
    members = [
      {'id': 'ada', 'name': 'Ada', 'role': 'admin', 'removable': false},
      {'id': 'ben', 'name': 'Ben', 'role': 'member', 'removable': true},
    ];
    invitations = [
      {
        'id': 'i1',
        'email': 'eve@example.com',
        'role': 'guest',
        'expires_at': '2030-01-02T12:00:00Z',
        'url': _link,
      },
    ];
    offeredRoles = ['admin', 'member'];
    results = [
      {'email': 'new@example.com', 'status': 'sent', 'detail': null},
    ];
    server = AccountSettingsServer();
    server.intercept = (request) {
      final isRead = request.method == 'GET';
      return switch (request.url.path.replaceFirst('/api/v1/', '')) {
        'family_members' => jsonResponse({'family_members': members}),
        'family_invitations' when isRead =>
          jsonResponse({'family_invitations': invitations, 'offered_roles': offeredRoles}),
        'family_invitations' => jsonResponse({'results': results}),
        'family_members/ben' || 'family_invitations/i1' => http.Response('', 204),
        _ => null,
      };
    };
  });

  Future<void> pump(WidgetTester tester) =>
      server.pump(tester, HouseholdMembersScreen(client: server.client));

  void answer(String method, String path, int status, Object? body) {
    final usual = server.intercept;
    server.intercept = (request) => request.method == method && request.url.path.endsWith(path)
        ? jsonResponse(body, status)
        : usual(request);
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> invite(WidgetTester tester, String emails) async {
    await tap(tester, find.text(strings.invite));
    await tester.enterText(find.byType(TextFormField), emails);
    await tap(tester, find.widgetWithText(FilledButton, strings.invite));
  }

  testWidgets('shows who belongs to the household and who is invited', (tester) async {
    await pump(tester);

    expect(find.text('Ada (you)'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);
    expect(find.text('Ben'), findsOneWidget);
    expect(find.byTooltip(strings.removeMember), findsOneWidget);
    expect(find.text('eve@example.com'), findsOneWidget);
    expect(find.textContaining('Guest · valid until'), findsOneWidget);
  });

  testWidgets('removes a member after a question', (tester) async {
    await pump(tester);
    await tap(tester, find.byTooltip(strings.removeMember));
    await tap(tester, find.text('Cancel'));
    expect(server.writes, isEmpty);

    await tap(tester, find.byTooltip(strings.removeMember));
    members = [members.first];
    await tap(tester, find.widgetWithText(FilledButton, strings.remove));

    expect(server.writes, [['DELETE', 'family_members/ben', null]]);
    expectPlainMessage(tester, strings.memberRemoved('Ben'));
    expect(find.text('Ben'), findsNothing);
  });

  testWidgets('says why a member stays', (tester) async {
    answer('DELETE', '/ben', 422,
        {'error': 'member_owns_other_family_data', 'message': 'Owns accounts elsewhere'});
    await pump(tester);
    await tap(tester, find.byTooltip(strings.removeMember));
    await tap(tester, find.widgetWithText(FilledButton, strings.remove));

    expectErrorMessage(tester, 'Owns accounts elsewhere');
    expect(find.text('Ben'), findsOneWidget);
  });

  testWidgets('cancels an invitation, also one that is gone', (tester) async {
    answer('DELETE', '/i1', 404, {'error': 'record_not_found', 'message': 'Not found'});
    await pump(tester);
    await tap(tester, find.byTooltip(strings.cancelInvitation));
    invitations = [];
    await tap(tester, find.widgetWithText(FilledButton, strings.cancelInvitation));

    expect(server.writes, [['DELETE', 'family_invitations/i1', null]]);
    expectErrorMessage(tester, 'This entry no longer exists, or you may not see it any more');
    expect(find.text(strings.pendingInvitations), findsNothing);
  });

  testWidgets('copies the link where the server hands it out', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await pump(tester);
    await tap(tester, find.byTooltip(strings.copyLink));
    expect(copied, [_link]);
    expectPlainMessage(tester, strings.linkCopied);
  });

  testWidgets('has no link to copy where the server sends mails', (tester) async {
    invitations = [{...invitations.single, 'url': null}];
    await pump(tester);

    expect(find.text('eve@example.com'), findsOneWidget);
    expect(find.byTooltip(strings.copyLink), findsNothing);
  });

  testWidgets('invites in the chosen role', (tester) async {
    await pump(tester);
    await tap(tester, find.text(strings.invite));
    await tap(tester, find.widgetWithText(FilledButton, strings.invite));
    expect(find.text(strings.emailsMissing), findsOneWidget);
    expect(server.writes, isEmpty);

    await tester.enterText(find.byType(TextFormField), 'new@example.com');
    await tap(tester, find.text('Member'));
    expect(find.text('Guest'), findsNothing);
    await tap(tester, find.text('Admin').last);
    await tap(tester, find.widgetWithText(FilledButton, strings.invite));

    expect(server.writes, [
      ['POST', 'family_invitations', {'emails': 'new@example.com', 'role': 'admin'}],
    ]);
    expectPlainMessage(tester, strings.invited(1));
    expect(find.text('Ben'), findsOneWidget);
  });

  testWidgets('tells to pass on the link when no mail goes out', (tester) async {
    results = [{...results.single, 'status': 'link_only'}];
    await pump(tester);
    await invite(tester, 'new@example.com');

    expectPlainMessage(tester, strings.passOnLinks);
  });

  testWidgets('keeps the addresses that failed for another try', (tester) async {
    results = [
      ...results,
      {'email': 'eve@example.com', 'status': 'invalid', 'detail': 'Already invited'},
    ];
    await pump(tester);
    await invite(tester, 'new@example.com, eve@example.com');

    expectErrorInSaveBar(tester, 'Invitation sent.\neve@example.com: Already invited');
    expect(tester.widget<TextFormField>(find.byType(TextFormField)).controller?.text,
        'eve@example.com');
  });

  testWidgets('tells to pass on the link also when another address failed', (tester) async {
    results = [
      {...results.single, 'status': 'link_only'},
      {'email': 'eve@example.com', 'status': 'invalid', 'detail': 'Already invited'},
    ];
    await pump(tester);
    await invite(tester, 'new@example.com, eve@example.com');

    expectErrorInSaveBar(tester, '${strings.passOnLinks}\neve@example.com: Already invited');
  });

  testWidgets('an invitation may be out when the answer is missing', (tester) async {
    answer('POST', '/family_invitations', 502, null);
    await pump(tester);
    await invite(tester, 'new@example.com');

    expectErrorInSaveBar(tester, strings.inviteUnanswered);
  });

  testWidgets('a member sees the lists but changes nothing', (tester) async {
    members = [for (final member in members) {...member, 'removable': false}];
    offeredRoles = [];
    await pump(tester);

    expect(find.text('Ben'), findsOneWidget);
    expect(find.byTooltip(strings.copyLink), findsOneWidget);
    for (final action in [strings.removeMember, strings.cancelInvitation]) {
      expect(find.byTooltip(action), findsNothing);
    }
    expect(find.text(strings.invite), findsNothing);
  });

  testWidgets('with an API key it says to sign in instead', (tester) async {
    for (final path in ['/family_members', '/family_invitations']) {
      answer('GET', path, 403, {'error': 'app_sign_in_required'});
    }
    await pump(tester);

    expect(find.text('Ben'), findsNothing);
    expect(find.textContaining('You are signed in with an API key'), findsOneWidget);
    expect(find.text(strings.invite), findsNothing);
  });

  testWidgets('explains an older server', (tester) async {
    answer('GET', '/family_members', 404, {'status': 404, 'error': 'Not Found'});
    await pump(tester);

    expect(find.textContaining('Your server cannot change'), findsOneWidget);
  });

  testWidgets('a failed reload keeps the list and offers no changes', (tester) async {
    await pump(tester);
    server.intercept = (_) => throw http.ClientException('offline');
    await tester.fling(find.text('Ben'), const Offset(0, 600), 2000);
    await tester.pumpAndSettle();

    expect(find.text('Ben'), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
    expect(find.text(strings.invite), findsNothing);
    final remove = find.widgetWithIcon(IconButton, Icons.person_remove_outlined);
    expect(tester.widget<IconButton>(remove).onPressed, isNull);
  });

  testWidgets('opens from the household page', (tester) async {
    await server.pump(tester, HouseholdSettingsScreen(store: server.store));
    await tap(tester, find.text(strings.title));

    expect(find.byType(HouseholdMembersScreen), findsOneWidget);
  });
}
