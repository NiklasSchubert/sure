import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/administration_service.dart';

import 'account_settings_server.dart';

export 'account_settings_server.dart' show choose, flip, jsonResponse, switchOf;

/// Answers each path with what the test puts there.
class AdministrationServer {
  final requests = <http.Request>[];

  /// By method and path below `/api/v1/`, such as `GET ai_prompts`.
  final answers = <String, FutureOr<http.Response> Function(http.Request request)>{};
  final openedPages = <Uri>[];

  late final service = AdministrationService(
    client: MockClient((request) async {
      requests.add(request);
      final answer = answers['${request.method} ${_path(request)}'];
      return await answer?.call(request) ??
          http.Response('{"status":404,"error":"Not Found"}', 404);
    }),
  );

  void answer(String request, Object? body, [int status = 200]) =>
      answers[request] = (_) => jsonResponse(body, status);

  /// The settings of a self-hosted server with [group] as the only one.
  void serveSettings(Map<String, dynamic> group) => this
    ..answer('GET instance_settings', {
      'groups': [
        {'key': group['key'], 'title': group['title']},
      ],
    })
    ..answer('GET instance_settings/${group['key']}', group);

  Future<bool> openLink(Uri page) async {
    openedPages.add(page);
    return true;
  }

  static String _path(http.Request request) => request.url.path.replaceFirst('/api/v1/', '');

  /// Method, path and body of every write, without the language.
  List<List<Object?>> get writes => [
        for (final request in requests)
          if (request.method != 'GET')
            [
              request.method,
              _path(request),
              if (request.body.isNotEmpty) jsonDecode(request.body)..remove('locale'),
            ],
      ];

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    Locale locale = const Locale('en'),
    Size size = const Size(540, 2400),
    double textScale = 1,
    bool settles = true,
  }) =>
      AccountSettingsServer().pump(
        tester,
        screen,
        locale: locale,
        size: size,
        textScale: textScale,
        settles: settles,
      );
}

Map<String, dynamic> settingField(
  String key,
  String kind, {
  Object? value,
  String? hint,
  String? placeholder,
  List<Map<String, dynamic>> choices = const [],
  bool fixed = false,
  bool? present,
}) =>
    {
      'key': key,
      'kind': kind,
      'label': 'Label of $key',
      'hint': hint,
      'value': value,
      'placeholder': placeholder,
      'choices': choices,
      'minimum': null,
      'maximum': null,
      'fixed': fixed,
      'present': present ?? value != null,
    };

Map<String, dynamic> settingChoice(String value, [String? hint]) =>
    {'value': value, 'label': 'Choice $value', 'hint': hint};

Map<String, dynamic> settingGroup(
  List<Map<String, dynamic>> fields, {
  String key = 'sync',
  String? note,
  List<Map<String, dynamic>> actions = const [],
}) =>
    {'key': key, 'title': 'Group $key', 'note': note, 'fields': fields, 'actions': actions};
