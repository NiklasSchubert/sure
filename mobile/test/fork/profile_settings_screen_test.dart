import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_settings_service.dart';
import 'package:sure_mobile/fork/account_settings_store.dart';
import 'package:sure_mobile/fork/phone_files.dart';
import 'package:sure_mobile/fork/profile_settings_screen.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/strings/account_settings_strings.dart';

import '../support/messages.dart';
import 'support/account_settings_server.dart';
import 'support/fake_phone_files.dart';

/// Files take real time that a widget test lacks.
class _Service extends AccountSettingsService {
  final AccountSettingsServer server;
  final uploads = <String>[];

  _Service(this.server) : super(client: server.client);

  @override
  Future<Map<String, dynamic>> uploadPicture({
    required String accessToken,
    required PickedFile picked,
  }) async {
    uploads.add(picked.name);
    return server.user = {...server.user, 'picture_id': 'new'};
  }
}

void main() {
  const strings = AccountSettingsStrings(Locale('en'));
  late AccountSettingsServer server;
  late _Service service;
  late FakePhoneFiles files;
  late List<Uri> pictureRequests;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
    server = AccountSettingsServer();
    service = _Service(server);
    files = FakePhoneFiles();
    pictureRequests = [];
  });

  Future<void> pump(WidgetTester tester, {Locale locale = const Locale('en'), double textScale = 1}) =>
      server.pump(
        tester,
        ProfileSettingsScreen(
          store: AccountSettingsStore(service: service),
          files: files,
          pictureClient: MockClient((request) async {
            pictureRequests.add(request.url);
            return http.Response('', 404);
          }),
        ),
        locale: locale,
        textScale: textScale,
        size: const Size(320, 3000),
      );

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('changes the name, also where the app shows it', (tester) async {
    await pump(tester);
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);

    await tester.tap(find.text('Ada Lovelace'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, ' Grace ');
    await tester.enterText(find.byType(TextFormField).last, 'Hopper');
    await save(tester);

    expect(server.writes, [
      ['PATCH', 'users/me', {'user': {'first_name': 'Grace', 'last_name': 'Hopper'}}],
    ]);
    expect(find.text('Grace Hopper'), findsOneWidget);
    expect(server.auth.user?.displayName, 'Grace Hopper');
  });

  testWidgets('an unchanged name is not sent, a changed one not lost unasked', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Ada Lovelace'));
    await tester.pumpAndSettle();
    await save(tester);
    expect(server.writes, isEmpty);
    expect(find.byType(TextFormField), findsNothing);

    await tester.tap(find.text('Ada Lovelace'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Grace');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(strings.discardQuestion), findsOneWidget);
  });

  testWidgets('a new address waits for its confirmation, which can be sent again', (tester) async {
    await pump(tester);
    expect(find.text(strings.resendConfirmation), findsNothing);

    await tester.tap(find.text('ada@example.com'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'nobody');
    await save(tester);
    expect(find.text(strings.emailInvalid), findsOneWidget);
    expect(server.writes, isEmpty);

    await tester.enterText(find.byType(TextFormField), 'grace@example.com');
    await save(tester);
    expect(find.text('ada@example.com'), findsOneWidget);
    expect(find.text(strings.emailPending('grace@example.com')), findsOneWidget);

    await tester.tap(find.text(strings.resendConfirmation));
    await tester.pumpAndSettle();
    expectPlainMessage(tester, strings.confirmationSent);
    expect(server.writes, [
      ['POST', 'users/me/email_change', {'email': 'grace@example.com'}],
      ['POST', 'users/me/email_change/resend', null],
    ]);
  });

  testWidgets('a refused address stays in the form', (tester) async {
    await pump(tester);
    await tester.tap(find.text('ada@example.com'));
    await tester.pumpAndSettle();
    server.intercept =
        (_) => jsonResponse({'error': 'validation_failed', 'message': 'Email is taken'}, 422);

    await tester.enterText(find.byType(TextFormField), 'ben@example.com');
    await save(tester);

    expectErrorInSaveBar(tester, 'Email is taken');
    expect(find.text('ben@example.com'), findsOneWidget);
  });

  testWidgets('says why the address cannot change with an API key', (tester) async {
    await pump(tester);
    await tester.tap(find.text('ada@example.com'));
    await tester.pumpAndSettle();
    server.intercept =
        (_) => jsonResponse({'error': 'app_sign_in_required', 'message': 'Only the app'}, 403);

    await tester.enterText(find.byType(TextFormField), 'grace@example.com');
    await save(tester);

    expect(find.textContaining('You are signed in with an API key'), findsOneWidget);
  });

  testWidgets('adds a picture, loads it from the server and removes it', (tester) async {
    files.picked = pickedFile('me.JPG');
    await pump(tester);
    expect(pictureRequests, isEmpty);
    expect(find.text(strings.removePicture), findsNothing);

    await tester.tap(find.text(strings.addPicture));
    await tester.pumpAndSettle();
    expect(service.uploads, ['me.JPG']);
    expect(files.calls, ['pick up to 10485760', 'delete /cache/picked']);
    expect(pictureRequests.single.path, '/api/v1/users/me/picture');
    expect(pictureRequests.single.query, 'v=new');

    await tester.tap(find.text(strings.removePicture));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);
    await tester.tap(find.text(strings.removePicture).last);
    await tester.pumpAndSettle();
    expect(server.writes, [['DELETE', 'users/me/picture', null]]);
    expect(find.text(strings.addPicture), findsOneWidget);
  });

  testWidgets('a file that is no picture is not sent', (tester) async {
    files.picked = pickedFile('me.gif');
    await pump(tester);

    await tester.tap(find.text(strings.addPicture));
    await tester.pumpAndSettle();

    expectErrorMessage(tester, strings.pictureType);
    expect(service.uploads, isEmpty);
    expect(files.calls.last, 'delete /cache/picked');
  });

  testWidgets('says that a picture is too large', (tester) async {
    files.failure = const PhoneFilesException(PhoneFilesFailure.tooLarge);
    await pump(tester);

    await tester.tap(find.text(strings.addPicture));
    await tester.pumpAndSettle();

    expectErrorMessage(tester, 'The file is too large. The limit is 10 MB.');
  });

  for (final locale in const [Locale('en'), Locale('de')]) {
    testWidgets('fits a small phone with large text in $locale', (tester) async {
      server.user = {...server.user, 'picture_id': 'a', 'unconfirmed_email': 'a.long.address@example.com'};
      await pump(tester, locale: locale, textScale: 2);

      expect(tester.takeException(), isNull);
      expect(find.text(AccountSettingsStrings(locale).changePicture), findsOneWidget);
    });
  }
}
