import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/account_settings_service.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/app_language.dart';
import 'package:sure_mobile/fork/phone_files.dart';

void main() {
  late http.Request sent;

  AccountSettingsService serviceAnswering(String body) => AccountSettingsService(
        client: MockClient((request) async {
          sent = request;
          return http.Response(body, 200);
        }),
      );

  test('asks for the choices in the language of the app', () async {
    debugAppLocale = const Locale('de');
    addTearDown(() => debugAppLocale = null);

    await serviceAnswering('{}').fetchChoices(accessToken: 't');

    expect(sent.url.path, '/api/v1/setting_choices');
    expect(sent.url.queryParameters, {'locale': 'de'});
  });

  test('uploads a picture with its type', () async {
    final directory = Directory.systemTemp.createTempSync();
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/picked')..writeAsStringSync('pixels');

    final user = await serviceAnswering('{"picture_id":"new"}').uploadPicture(
      accessToken: 't',
      picked: PickedFile(file: file, name: 'me.JPG', size: 6),
    );

    expect(user, {'picture_id': 'new'});
    expect((sent.method, sent.url.path), ('POST', '/api/v1/users/me/picture'));
    expect(sent.body, contains('name="file"; filename="me.JPG"'));
    expect(sent.body, contains('content-type: image/jpeg'));
  });

  test('knows which pictures the server takes', () {
    String? typeOf(String name) => AccountSettingsService.pictureType(
          PickedFile(file: File('x'), name: name, size: 1),
        )?.mimeType;

    expect([typeOf('a.png'), typeOf('a.jpeg'), typeOf('a.gif'), typeOf('a')],
        ['image/png', 'image/jpeg', null, null]);
  });

  test('an answer it cannot read is a failure', () {
    expect(
      serviceAnswering('[]').fetchUser(accessToken: 't'),
      throwsA(isA<ForkApiException>()),
    );
  });
}
